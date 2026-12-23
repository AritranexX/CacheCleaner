'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { makePathTools } = require('./paths');

const THRESHOLD_BYTES = 20_000_000;

class CacheRules {
  constructor(options = {}) {
    const win = options.win !== undefined ? options.win : process.platform === 'win32';
    this.win = win;
    this.t = makePathTools(win);
    const join = (...parts) => this.t.join(...parts);
    const norm = (p) => this.t.normalize(p);

    const home = norm(options.homePath || os.homedir());
    this.homePath = home;
    this.localAppData = norm(options.localAppData || join(home, 'AppData', 'Local'));
    this.appData = norm(options.appData || join(home, 'AppData', 'Roaming'));
    this.appDataLow = norm(options.appDataLow || join(home, 'AppData', 'LocalLow'));
    this.thresholdBytes = options.thresholdBytes !== undefined ? options.thresholdBytes : THRESHOLD_BYTES;

    // Fixed drive roots such as "C:\\". The system drive comes first.
    const drives = options.fixedDrives || (win ? defaultFixedDrives() : []);
    this.fixedDrives = [...new Set(drives.map(norm))];

    // Recycle Bin folders that belong to this user, one per drive: "<drive>\\$Recycle.Bin\\<SID>".
    this.recycleBinDirs = (options.recycleBinDirs || []).map(norm);
    this.readRecycleRecord = options.readRecycleRecord || null;

    this.systemDrive = norm(options.systemDrive || (win ? (process.env.SystemDrive || 'C:') + '\\' : '/'));

    const rel = (...parts) => join(home, ...parts);

    // Credentials, encryption keys, messages and other data that is never a cache target.
    this.protectedPaths = [
      join(this.localAppData, 'Packages'),
      join(this.localAppData, 'Microsoft', 'Windows', 'WebCache'),
      join(this.localAppData, 'Microsoft', 'Credentials'),
      join(this.localAppData, 'Microsoft', 'Protect'),
      join(this.localAppData, 'Microsoft', 'Vault'),
      join(this.localAppData, 'Microsoft', 'Windows', 'Notifications'),
      join(this.appData, 'Microsoft', 'Credentials'),
      join(this.appData, 'Microsoft', 'Protect'),
      join(this.appData, 'Microsoft', 'Crypto'),
      join(this.appData, 'Microsoft', 'SystemCertificates'),
      join(this.appData, 'Microsoft', 'Signatures'),
      join(this.appData, 'Microsoft', 'Vault'),
      join(this.appData, 'Microsoft', 'Windows', 'Start Menu'),
      rel('.ssh'), rel('.gnupg'), rel('.aws'), rel('.kube'), rel('.docker'),
      rel('.azure'), rel('.password-store'), rel('.config'), rel('.local', 'share'),
      rel('AppData', 'Roaming', 'Microsoft', 'Windows', 'PowerShell', 'PSReadLine'),
    ];

    // Cloud sync folders are skipped completely.
    this.cloudRoots = new Set();
    for (const envName of ['OneDrive', 'OneDriveConsumer', 'OneDriveCommercial']) {
      if (process.env[envName]) this.cloudRoots.add(norm(process.env[envName]));
    }
    for (const name of ['OneDrive', 'OneDrive - Personal', 'OneDrive - Business', 'Dropbox', 'Google Drive', 'My Drive', 'iCloudDrive', 'SharePoint']) {
      this.cloudRoots.add(rel(name));
    }
    this.cloudNames = ['onedrive', 'dropbox', 'google drive', 'my drive', 'iclouddrive'];

    // Directories at a drive root that the scan never enters.
    this.prunedAtDriveRoot = /^(windows|program files|program files \(x86\)|programdata|recovery|perflogs|boot|efi|\$winreagent|config\.msi|msocache|system volume information|documents and settings|longpaths)$/i;
  }

  // MARK: - Path helpers

  lower(p) { return this.t.lower(p); }

  sep() { return this.t.lib.sep; }

  isAtOrBelow(p, prefix) { return this.t.isAtOrBelow(p, prefix); }

  isInHome(p) {
    return this.isAtOrBelow(p, this.homePath) && this.lower(p) !== this.lower(this.homePath);
  }

  isDriveRoot(p) {
    return this.fixedDrives.some((d) => this.lower(d) === this.lower(p));
  }

  isInAppDataZone(p) {
    return this.isAtOrBelow(p, this.localAppData)
      || this.isAtOrBelow(p, this.appData)
      || this.isAtOrBelow(p, this.appDataLow);
  }

  isCloudPath(p) {
    for (const root of this.cloudRoots) {
      if (this.isAtOrBelow(p, root)) return true;
    }
    if (this.isInHome(p)) {
      const relLower = this.lower(p.slice(this.homePath.length + 1));
      const parts = relLower.split(this.sep());
      if (this.cloudNames.includes(parts[0]) && parts.length > 0) return true;
    }
    return false;
  }

  isProtectedPath(p) {
    if (this.lower(p) === this.lower(this.homePath)) return true;
    for (const prefix of this.protectedPaths) {
      if (this.isAtOrBelow(p, prefix)) return true;
    }
    return false;
  }

  // Hidden source-control folders are never entered or offered.
  static VCS = new Set(['.git', '.svn', '.hg']);

  hasProtectedAncestor(p) {
    for (const part of p.split(this.sep())) {
      if (!part) continue;
      if (CacheRules.VCS.has(part.toLowerCase())) return true;
    }
    return false;
  }

  // A Windows folder that belongs to another user, or a public/default profile, is not scanned.
  isForeignProfile(p) {
    const sep = this.sep();
    const usersDir = this.joinHomeUsersDir();
    if (!usersDir) return false;
    if (!this.isAtOrBelow(p, usersDir)) return false;
    if (this.lower(p) === this.lower(usersDir)) return false;
    const rest = p.slice(usersDir.length + 1);
    const first = rest.split(sep)[0];
    const homeName = this.t.basename(this.homePath);
    return this.lower(first) !== this.lower(homeName);
  }

  joinHomeUsersDir() {
    // The parent folder of the user profile, for example "C:\\Users".
    const sep = this.sep();
    const idx = this.homePath.lastIndexOf(sep);
    if (idx <= 0) return null;
    if (this.win && idx === 2 && this.homePath[1] === ':') return null;
    return this.homePath.slice(0, idx);
  }

  isSystemDenied(p) {
    // Directories at any drive root that hold Windows itself or shared program data.
    if (this.isDriveRoot(this.t.dirname(p))) {
      const name = this.t.basename(p);
      if (this.prunedAtDriveRoot.test(name)) return true;
    }
    const sys = this.systemDrive;
    const sysNames = ['windows', 'program files', 'program files (x86)', 'programdata', 'recovery', 'perflogs', 'boot', 'efi', 'config.msi', 'msocache', '$winreagent', 'system volume information'];
    if (this.isAtOrBelow(p, sys)) {
      const rest = this.lower(p.slice(sys.length)).replace(/^[\\/]+/, '');
      const first = rest.split(this.sep())[0];
      if (first && sysNames.includes(first)) return true;
    }
    return false;
  }

  // MARK: - Discovery prune

  shouldSkipSubtree(p, name) {
    const lowerName = name.toLowerCase();
    if (CacheRules.VCS.has(lowerName)) return true;
    if (this.isRecycleRoot(p)) return false; // handled specially by the scanner
    if (this.isRecycleBinDir(p)) return false; // handled specially by the scanner
    if (this.isForeignProfile(p)) return true;
    // The home folder itself is protected from deletion, but the scan must enter it.
    if (this.lower(p) !== this.lower(this.homePath) && this.isProtectedPath(p)) return true;
    if (this.isCloudPath(p)) return true;
    if (this.isSystemDenied(p)) return true;
    return false;
  }

  // MARK: - Cache names

  static normalizeName(name) {
    return name.toLowerCase().replace(/[\s\-_]/g, '');
  }

  // "Cache", "Caches", "GPUCache", "Code Cache", "CacheStorage", "CachedData", "cache2"...
  static isStrongCacheName(name) {
    const n = CacheRules.normalizeName(name);
    if (!n) return false;
    if (n.endsWith('cache') || n.endsWith('caches')) return true;
    if (['cachestorage', 'cacheddata', 'cacheddatas', 'cachestore', 'cachedatamodel'].includes(n)) return true;
    for (const prefix of ['cache', 'caches']) {
      if (n.startsWith(prefix)) {
        const rest = n.slice(prefix.length);
        if (rest.length > 0 && /^[0-9]+$/.test(rest)) return true;
      }
    }
    return false;
  }

  static isStandaloneCacheFileName(name) {
    const lower = name.toLowerCase();
    if (lower.endsWith('.cache')) return true;
    return ['cache', 'cache.db', 'caches.db', 'cache.sqlite', 'cache.sqlite3'].includes(lower);
  }

  static DEV_EXACT_NAMES = new Set([
    '__pycache__', '.pytest_cache', '.mypy_cache', '.ruff_cache', '.parcel-cache',
    '_cacache', '.cache', 'deriveddata',
  ]);

  devSuffixes() {
    const s = this.sep();
    return [
      `${s}.gradle${s}caches`, `${s}.yarn${s}cache`, `${s}.next${s}cache`, `${s}.turbo${s}cache`,
      `${s}.angular${s}cache`, `${s}.cargo${s}registry${s}cache`, `${s}.bun${s}install${s}cache`,
      `${s}coreSimulator${s}Caches`.toLowerCase(),
    ];
  }

  // Tool caches that are unmistakably generated, even in a projects folder or on another drive.
  isKnownDevCacheDirectory(p, name) {
    const lower = name.toLowerCase();
    if (CacheRules.DEV_EXACT_NAMES.has(lower)) return true;
    const pl = this.lower(p);
    for (const suffix of this.devSuffixes()) {
      if (pl.endsWith(suffix)) return true;
    }
    return false;
  }

  // MARK: - What is a cache?

  isInetCache(p) {
    return this.lower(p) === this.lower(this.t.join(this.localAppData, 'Microsoft', 'Windows', 'INetCache'));
  }

  isCacheContainer(p) {
    if (this.isInetCache(p)) return true;
    return false;
  }

  isRecycleRoot(p) {
    if (!this.win) {
      // Test fixtures keep Windows layout under one root.
      return this.lower(this.t.basename(p)) === '$recycle.bin';
    }
    return /(^|[\\/])\$recycle\.bin$/i.test(p) && this.isDriveRoot(this.t.dirname(p));
  }

  isRecycleBinDir(p) {
    return this.recycleBinDirs.some((d) => this.lower(d) === this.lower(p));
  }

  isEligibleContainerChild(parent, childPath, name, isDir) {
    if (!this.isCacheContainer(parent)) return false;
    if (this.lower(this.t.dirname(childPath)) !== this.lower(parent)) return false;
    if (this.hasProtectedAncestor(childPath)) return false;
    if (this.isProtectedPath(childPath) || this.isCloudPath(childPath)) return false;
    if (this.isDeniedPath(childPath)) return false;
    return true;
  }

  isDeniedPath(p) {
    return this.isSystemDenied(p) || this.isForeignProfile(p);
  }

  isEligibleTrashOriginal(originalPath, name, isDir) {
    if (this.hasProtectedAncestor(originalPath)) return false;
    if (isDir) return CacheRules.isStrongCacheName(name);
    return CacheRules.isStandaloneCacheFileName(name);
  }

  isEligibleStandaloneFile(p, name) {
    if (!this.isInHome(p)) return false;
    if (this.isProtectedPath(p) || this.isCloudPath(p) || this.isSystemDenied(p)) return false;
    if (this.hasProtectedAncestor(p)) return false;
    const lower = name.toLowerCase();
    if (lower.endsWith('.cache')) return true;
    if (['cache.db', 'caches.db', 'cache.sqlite', 'cache.sqlite3'].includes(lower)) {
      return this.isInAppDataZone(p);
    }
    return false;
  }

  isWholeDirectoryCandidate(p, name) {
    if (this.isProtectedPath(p) || this.isCloudPath(p) || this.isSystemDenied(p) || this.isForeignProfile(p)) return false;
    if (this.hasProtectedAncestor(p)) return false;
    if (this.isCacheContainer(p) || this.isRecycleBinDir(p) || this.isRecycleRoot(p)) return false;
    if (this.isKnownDevCacheDirectory(p, name)) return true;
    // App caches: strong cache name inside this user's AppData folders.
    return this.isInAppDataZone(p) && CacheRules.isStrongCacheName(name);
  }

  // MARK: - Categories

  isDeveloperPath(p) {
    const pl = this.lower(p);
    const sep = this.sep();
    const homeLower = this.lower(this.homePath);
    // Anything in the home folder that is not under AppData is a tool or project folder.
    if (this.isInHome(p)) {
      const appDataPrefix = homeLower + sep + 'appdata' + sep;
      if (!pl.startsWith(appDataPrefix)) return true;
      // Known developer package caches inside AppData.
      for (const name of ['npm-cache', 'pip', 'uv', 'ms-playwright', 'yarn', 'bun', 'node-gyp', 'go-build', 'homebrew', 'cocoapods', 'jetbrains', 'gradle', 'cargo', 'pnpm']) {
        const marker = sep + name + sep;
        if (pl.includes(marker) || pl.endsWith(sep + name)) return true;
      }
    }
    for (const segment of [`${sep}.gradle${sep}caches`, `${sep}.cargo${sep}registry${sep}cache`, `${sep}.bun${sep}install${sep}cache`, `${sep}_cacache`]) {
      if (pl.includes(segment)) return true;
    }
    return false;
  }

  categoryFor(p, kind) {
    if (kind === 'recycle') return 'trash';
    if (this.isDeveloperPath(p)) return 'developer';
    return 'apps';
  }

  // MARK: - Removal checks

  lstat(p) {
    try {
      const info = fs.lstatSync(p);
      return {
        isSymbolicLink: info.isSymbolicLink(),
        isDirectory: info.isDirectory(),
        isFile: info.isFile(),
        uid: info.uid,
        dev: info.dev,
      };
    } catch {
      return null;
    }
  }

  static isLexicallySafe(p) {
    if (!p || typeof p !== 'string') return false;
    if (p.includes('\0')) return false;
    if (!(p.startsWith('/') || /^[A-Za-z]:[\\/]/.test(p))) return false;
    const parts = p.split(/[\\/]/);
    for (const part of parts) {
      if (part === '.' || part === '..') return false;
    }
    return true;
  }

  // Checks that this user can remove the item with normal rights.
  canPotentiallyRemove(p) {
    const item = this.lstat(p);
    if (!item) return false;
    const parent = this.t.dirname(p);
    let parentInfo;
    try {
      parentInfo = fs.statSync(parent);
    } catch {
      return false;
    }
    if (!parentInfo.isDirectory()) return false;
    try {
      fs.accessSync(parent, fs.constants.W_OK);
    } catch {
      return false;
    }
    return true;
  }

  sameParent(p) {
    const parent = this.t.dirname(p);
    try {
      const real = fs.realpathSync.native ? fs.realpathSync.native(parent) : fs.realpathSync(parent);
      return this.lower(real) === this.lower(parent);
    } catch {
      return false;
    }
  }

  // Checked again right before deletion. Returns null when allowed, or a short reason string.
  deletionRefusal(item) {
    const p = item.path;
    if (!CacheRules.isLexicallySafe(p)) return 'Skipped: unsafe path.';

    if (item.kind === 'recycle') return this.recycleRefusal(item);

    const info = this.lstat(p);
    if (!info) return 'It was already removed.';
    if (info.isSymbolicLink) return 'It changed into a link.';
    if (item.kind === 'containerChild') {
      if (!info.isDirectory && !info.isFile) return 'Skipped: not a regular file or folder.';
      if (info.isDirectory !== item.isDirectory) return 'It changed since the scan. Scan again.';
      if (!this.sameParent(p)) return 'Its folder location changed.';
      const parent = this.t.dirname(p);
      const name = this.t.basename(p);
      if (!this.isEligibleContainerChild(parent, p, name, info.isDirectory)) return 'Skipped: not a cache.';
      if (!this.canPotentiallyRemove(p)) return 'Permission denied.';
      return null;
    }

    // Everything else must be a folder or file directly described by the rules.
    if (!info.isDirectory && !info.isFile) return 'Skipped: not a regular file or folder.';
    if (info.isDirectory !== item.isDirectory) return 'It changed since the scan. Scan again.';
    if (!this.sameParent(p)) return 'Its folder location changed.';

    const name = this.t.basename(p);
    if (this.isProtectedPath(p) || this.isCloudPath(p) || this.isDeniedPath(p)) return 'Skipped: protected location.';
    if (this.hasProtectedAncestor(p)) return 'Skipped: inside a protected source-control or package folder.';
    if (this.isCacheContainer(p) || this.isRecycleBinDir(p) || this.isRecycleRoot(p)) return 'Cache containers are not erased directly.';

    let allowed = false;
    if (info.isDirectory && this.isWholeDirectoryCandidate(p, name)) allowed = true;
    if (!info.isDirectory && this.isEligibleStandaloneFile(p, name)) allowed = true;
    if (!allowed) return 'Skipped: not a cache location.';
    if (!this.canPotentiallyRemove(p)) return 'Permission denied.';
    return null;
  }

  recycleRefusal(item) {
    const rec = item.recycle;
    if (!rec || !rec.infoPath || !rec.dataPath || !rec.originalPath) return 'Skipped: not a cache.';
    if (!CacheRules.isLexicallySafe(rec.infoPath) || !CacheRules.isLexicallySafe(rec.dataPath)) return 'Skipped: unsafe path.';
    const dir = this.t.dirname(rec.infoPath);
    if (!this.isRecycleBinDir(dir)) return 'Skipped: protected location.';
    if (this.lower(this.t.dirname(rec.dataPath)) !== this.lower(dir)) return 'Skipped: unsafe path.';
    const infoName = this.t.basename(rec.infoPath);
    const dataName = this.t.basename(rec.dataPath);
    if (!/^\$i/i.test(infoName) || !/^\$r/i.test(dataName)) return 'Skipped: not a cache.';
    if (this.lower(infoName.slice(2)) !== this.lower(dataName.slice(2))) return 'Skipped: unsafe path.';

    const infoStat = this.lstat(rec.infoPath);
    if (!infoStat) return 'It was already removed.';
    if (infoStat.isSymbolicLink || !infoStat.isFile) return 'Skipped: unsafe recycle record.';
    const dataStat = this.lstat(rec.dataPath);
    if (!dataStat) return 'It was already removed.';
    if (dataStat.isSymbolicLink) return 'It changed into a link.';
    if (!dataStat.isDirectory && !dataStat.isFile) return 'Skipped: not a regular file or folder.';
    if (dataStat.isDirectory !== item.isDirectory) return 'It changed since the scan. Scan again.';

    if (!this.readRecycleRecord) return 'Skipped: not a cache.';
    let record;
    try {
      record = this.readRecycleRecord(rec.infoPath);
    } catch {
      return 'Skipped: unsafe recycle record.';
    }
    if (!record || !record.originalPath) return 'Skipped: unsafe recycle record.';
    if (this.lower(record.originalPath) !== this.lower(rec.originalPath)) return 'Skipped: unsafe recycle record.';
    const base = this.t.basename(record.originalPath);
    if (!this.isEligibleTrashOriginal(record.originalPath, base, dataStat.isDirectory)) return 'Skipped: not a cache.';
    if (!this.canPotentiallyRemove(rec.dataPath)) return 'Permission denied.';
    return null;
  }
}

function defaultFixedDrives() {
  // Uses PowerShell once to list fixed local drives. Falls back to the system drive.
  const fallback = [(process.env.SystemDrive || 'C:') + '\\'];
  try {
    const { execFileSync } = require('child_process');
    const out = execFileSync(
      'powershell.exe',
      ['-NoProfile', '-NonInteractive', '-Command', 'Get-CimInstance Win32_LogicalDisk | Where-Object {$_.DriveType -eq 3} | ForEach-Object {$_.DeviceID}'],
      { encoding: 'utf8', timeout: 8000, windowsHide: true }
    );
    const drives = out.split(/\r?\n/).map((s) => s.trim()).filter((s) => /^[A-Za-z]:$/.test(s)).map((s) => s + '\\');
    const all = [...new Set([...fallback, ...drives])];
    return all;
  } catch {
    return fallback;
  }
}

module.exports = { CacheRules, THRESHOLD_BYTES, defaultFixedDrives };
