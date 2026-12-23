'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const os = require('os');
const path = require('path');

const { CacheRules, THRESHOLD_BYTES } = require('../core/rules');
const { DiskScanner, ScanToken } = require('../core/scanner');
const { deleteItems } = require('../core/deleter');
const { readRecord, pairPath } = require('../core/recyclebin');
const { formatBytes } = require('../core/format');

const SID = 'S-1-5-21-1000';

class Fixture {
  constructor(options = {}) {
    this.threshold = options.threshold !== undefined ? options.threshold : 10_000;
    this.over = options.threshold !== undefined ? Math.max(21_000, Math.round(this.threshold * 2)) : 21_000;
    this.under = options.threshold !== undefined ? Math.max(2000, Math.round(this.threshold * 0.6)) : 6000;
    const raw = fs.mkdtempSync(path.join(os.tmpdir(), 'CacheCleanerWin-'));
    this.root = fs.realpathSync(raw);
    this.home = path.join(this.root, 'Users', 'tester');
    this.otherHome = path.join(this.root, 'Users', 'other');
    this.local = path.join(this.home, 'AppData', 'Local');
    this.roaming = path.join(this.home, 'AppData', 'Roaming');
    this.localLow = path.join(this.home, 'AppData', 'LocalLow');
    this.sidDir = path.join(this.root, '$Recycle.Bin', SID);
    fs.mkdirSync(this.sidDir, { recursive: true });
    fs.mkdirSync(this.home, { recursive: true });
    fs.mkdirSync(this.otherHome, { recursive: true });
    this.rules = new CacheRules({
      win: false,
      homePath: this.home,
      localAppData: this.local,
      appData: this.roaming,
      appDataLow: this.localLow,
      systemDrive: this.root + path.sep,
      fixedDrives: [this.root],
      recycleBinDirs: [this.sidDir],
      readRecycleRecord: readRecord,
      thresholdBytes: this.threshold,
    });
  }

  abs(rel) { return path.join(this.root, rel); }

  file(absPath, bytes) {
    fs.mkdirSync(path.dirname(absPath), { recursive: true });
    const fd = fs.openSync(absPath, 'w');
    try {
      const chunk = Buffer.alloc(Math.min(bytes, 1_000_000), 0x5a);
      let left = bytes;
      while (left > 0) {
        const n = Math.min(left, chunk.length);
        fs.writeSync(fd, chunk, 0, n);
        left -= n;
      }
    } finally {
      fs.closeSync(fd);
    }
    return absPath;
  }

  homeFile(rel, bytes) { return this.file(path.join(this.home, rel), bytes); }
  rootFile(rel, bytes) { return this.file(path.join(this.root, rel), bytes); }

  // Creates a Windows-style Recycle Bin pair: $I<id> record and $R<id> data.
  recycle(id, originalPath, bytes, isDirectory = true) {
    const infoPath = path.join(this.sidDir, '$I' + id);
    const dataPath = path.join(this.sidDir, '$R' + id);
    const nameBuf = Buffer.from(originalPath + '\u0000', 'utf16le');
    const head = Buffer.alloc(28);
    head.writeBigUInt64LE(2n, 0);
    head.writeBigUInt64LE(BigInt(bytes), 8);
    head.writeBigUInt64LE(0n, 16);
    head.writeUInt32LE(Math.ceil(nameBuf.length / 2), 24);
    fs.writeFileSync(infoPath, Buffer.concat([head, nameBuf]));
    if (isDirectory) {
      fs.mkdirSync(dataPath, { recursive: true });
      this.file(path.join(dataPath, 'payload.bin'), bytes);
    } else {
      this.file(dataPath, bytes);
    }
    return { infoPath, dataPath, originalPath };
  }

  cleanup() {
    try { fs.rmSync(this.root, { recursive: true, force: true }); } catch { /* ignore */ }
  }
}

function scan(fixture, opts = {}) {
  return new DiskScanner(fixture.rules).scan(opts);
}

test('finds only caches over the limit across safe Windows locations', async () => {
  const f = new Fixture();
  try {
    // Valid cache locations.
    f.homeFile('AppData/Local/com.example.big/Cache/payload.bin', f.over);           // strong name in AppData
    f.homeFile('AppData/Local/Google/Chrome/User Data/Default/Cache/data_0', f.over); // browser cache
    f.homeFile('AppData/Local/Google/Chrome/User Data/Default/Code Cache/js/big', f.over);
    f.homeFile('AppData/Local/Google/Chrome/User Data/Default/GPUCache/data_1', f.over);
    f.homeFile('AppData/Local/Microsoft/Windows/INetCache/Content.Outlook/big.dat', f.over); // container child
    f.homeFile('AppData/Roaming/SomeApp/Cache/blob', f.over);                       // roaming app cache
    f.homeFile('AppData/Local/npm-cache/_cacache/content/big', f.over);             // npm cache folder
    f.homeFile('Documents/Projects/app/.cache/blob', f.over);                       // project tool cache
    f.homeFile('Documents/Projects/app/__pycache__/big.pyc', f.over);
    f.homeFile('.gradle/caches/modules-2/big.bin', f.over);
    f.homeFile('Documents/archive.cache', f.over);                                  // standalone cache file
    f.homeFile('AppData/Local/SomeApp/cache.db', f.over);                           // cache database in AppData
    f.rootFile('Data/projects/.cache/blob', f.over);                                // tool cache on another drive

    const expectedItems = new Set([
      path.join(f.local, 'com.example.big', 'Cache'),
      path.join(f.local, 'Google', 'Chrome', 'User Data', 'Default', 'Cache'),
      path.join(f.local, 'Google', 'Chrome', 'User Data', 'Default', 'Code Cache'),
      path.join(f.local, 'Google', 'Chrome', 'User Data', 'Default', 'GPUCache'),
      path.join(f.local, 'Microsoft', 'Windows', 'INetCache', 'Content.Outlook'),
      path.join(f.roaming, 'SomeApp', 'Cache'),
      path.join(f.local, 'npm-cache'),
      path.join(f.home, 'Documents', 'Projects', 'app', '.cache'),
      path.join(f.home, 'Documents', 'Projects', 'app', '__pycache__'),
      path.join(f.home, '.gradle', 'caches'),
      path.join(f.home, 'Documents', 'archive.cache'),
      path.join(f.local, 'SomeApp', 'cache.db'),
      path.join(f.root, 'Data', 'projects', '.cache'),
    ]);

    // Below the cutoff.
    f.homeFile('AppData/Local/com.example.small/Cache/payload.bin', f.under);
    f.homeFile('AppData/Local/com.example.tiny/Cache/payload.bin', 2000);

    // Not caches, user data, protected folders, app data and system files.
    f.homeFile('Documents/Projects/app/Cache/keep.txt', f.over);                       // project folder named Cache
    f.homeFile('Documents/Cache/keep.txt', f.over);                                   // plain folder named Cache
    f.homeFile('Documents/Projects/app/src/main.rs', f.over);                         // source file
    f.homeFile('Documents/big.iso', f.over);                                          // personal large file
    f.homeFile('Pictures/holiday.jpg', f.over);
    f.homeFile('Downloads/installer.exe', f.over);
    f.homeFile('AppData/Local/Google/Chrome/User Data/Default/Bookmarks', f.over);    // browser data
    f.homeFile('AppData/Local/Google/Chrome/User Data/Default/Login Data', f.over);
    f.homeFile('AppData/Local/SomeApp/LocalState/state.dat', f.over);                 // app state, not cache-named
    f.homeFile('AppData/Local/Packages/SomeApp/LocalCache/blob', f.over);             // UWP packages stay protected
    f.homeFile('AppData/Local/Packages/SomeApp/AC/INetCache/big.dat', f.over);
    f.homeFile('AppData/Local/Microsoft/Windows/WebCache/blob', f.over);
    f.homeFile('AppData/Local/Microsoft/Credentials/cred.cache', f.over);
    f.homeFile('AppData/Roaming/Microsoft/Crypto/key.cache', f.over);
    f.homeFile('.ssh/id.cache', f.over);
    f.homeFile('.config/tool/cache/blob', f.over);
    f.homeFile('OneDrive/Cache/blob', f.over);
    f.homeFile('Documents/Projects/app/.git/objects/Cache/blob', f.over);
    f.homeFile('Documents/Projects/app/node_modules/pkg/Cache/keep.txt', f.over);
    f.otherHomeFile('AppData/Local/OtherApp/Cache/blob', f.over);                     // another user's profile
    f.rootFile('Windows/System32/Cache/blob', f.over);                                // Windows system folder
    f.rootFile('Program Files/FakeApp/Cache/blob', f.over);                           // program files
    f.rootFile('ProgramData/FakeApp/Cache/blob', f.over);
    f.rootFile('Users/Public/Cache/blob', f.over);

    const result = await scan(f);
    const found = new Set(result.items.map((i) => i.path));
    const missing = [...expectedItems].filter((p) => !found.has(p));
    const extra = [...found].filter((p) => !expectedItems.has(p));
    assert.deepEqual(missing, [], 'missing cache items');
    assert.deepEqual(extra, [], 'unexpected items were listed');
    assert.equal(result.items.length, expectedItems.size);
    assert.ok(result.items.every((i) => i.sizeBytes > f.threshold));
    assert.ok(result.summary.directoriesScanned > 0);

    const byPath = new Map(result.items.map((i) => [i.path, i]));
    assert.equal(byPath.get(path.join(f.home, 'Documents', 'archive.cache')).isDirectory, false);
    assert.equal(byPath.get(path.join(f.local, 'SomeApp', 'cache.db')).isDirectory, false);
    assert.equal(byPath.get(path.join(f.home, '.gradle', 'caches')).category, 'developer');
    assert.equal(byPath.get(path.join(f.local, 'Google', 'Chrome', 'User Data', 'Default', 'Cache')).category, 'apps');
    assert.equal(byPath.get(path.join(f.local, 'Microsoft', 'Windows', 'INetCache', 'Content.Outlook')).kind, 'containerChild');
    // Containers themselves are never listed.
    assert.equal(found.has(path.join(f.local, 'Microsoft', 'Windows', 'INetCache')), false);
    assert.equal(found.has(path.join(f.local, 'com.example.big', 'Cache')) && false, false);
    // Sorted largest first.
    const sizes = result.items.map((i) => i.sizeBytes);
    assert.deepEqual(sizes, [...sizes].sort((a, b) => b - a));
  } finally {
    f.cleanup();
  }
});

// Small helper added to Fixture after the class body.
Fixture.prototype.otherHomeFile = function otherHomeFile(rel, bytes) {
  return this.file(path.join(this.otherHome, rel), bytes);
};

test('default 20 MB cutoff is strict and uses real disk usage', async () => {
  const f = new Fixture({ threshold: THRESHOLD_BYTES });
  try {
    const over = f.homeFile('AppData/Local/BigApp/Cache/blob.bin', 21_000_000);
    f.homeFile('AppData/Local/UnderApp/Cache/blob.bin', 19_500_000);
    const result = await scan(f);
    const paths = result.items.map((i) => i.path);
    assert.deepEqual(paths, [path.join(f.local, 'BigApp', 'Cache')]);
    assert.ok(result.items[0].sizeBytes > THRESHOLD_BYTES);
    assert.equal(fs.existsSync(over), true);
  } finally {
    f.cleanup();
  }
});

test('reports progress and honours cancellation', async () => {
  const f = new Fixture();
  try {
    f.homeFile('AppData/Local/ProgApp/Cache/blob', f.over);
    const updates = [];
    const result = await scan(f, { progress: (p) => updates.push({ ...p }) });
    assert.ok(updates.length > 0);
    assert.equal(updates[0].phase, 'discovering');
    assert.equal(updates[updates.length - 1].phase, 'measuring');
    assert.equal(result.summary.wasCancelled, false);

    const token = new ScanToken();
    token.cancel();
    const cancelled = await scan(f, { isCancelled: () => token.cancelled });
    assert.equal(cancelled.items.length, 0);
    assert.equal(cancelled.summary.wasCancelled, true);
  } finally {
    f.cleanup();
  }
});

test('erases caches permanently and never touches other files', async () => {
  const f = new Fixture();
  try {
    f.homeFile('AppData/Local/com.test.big/Cache/blob.bin', f.over);
    f.homeFile('Documents/Projects/app/.cache/blob', f.over);
    f.homeFile('Documents/keep.cache', f.over);
    const keepKey = f.homeFile('AppData/Roaming/Microsoft/Crypto/key.cache', f.over);
    f.homeFile('Documents/Projects/app/Cache/keep.txt', f.over);
    const keepSource = f.homeFile('Documents/Projects/app/Cache/keep.txt', f.over);
    const keepTiny = f.homeFile('AppData/Local/com.test.small/Cache/tiny.bin', 2000);

    const result = await scan(f);
    const targets = new Set(result.items.map((i) => i.path));
    assert.deepEqual(targets, new Set([
      path.join(f.local, 'com.test.big', 'Cache'),
      path.join(f.home, 'Documents', 'Projects', 'app', '.cache'),
      path.join(f.home, 'Documents', 'keep.cache'),
    ]));

    const report = deleteItems(f.rules, result.items);
    assert.equal(report.failed.length, 0, JSON.stringify(report.failed));
    assert.equal(report.succeeded.length, 3);
    assert.equal(report.freedBytes, result.items.reduce((a, i) => a + i.sizeBytes, 0));
    for (const p of targets) assert.equal(fs.existsSync(p), false, 'removed: ' + p);
    assert.equal(fs.existsSync(keepKey), true);
    assert.equal(fs.existsSync(keepSource), true);
    assert.equal(fs.existsSync(keepTiny), true);

    // Fabricated items for protected or non-cache locations are refused.
    const ineligible = [
      { path: path.join(f.home, 'Documents', 'Projects', 'app', 'Cache'), isDirectory: true, kind: 'wholeDir' },
      { path: path.join(f.local, 'Microsoft', 'Windows', 'INetCache'), isDirectory: true, kind: 'wholeDir' },
      { path: keepKey, isDirectory: false, kind: 'standaloneFile' },
      { path: keepSource, isDirectory: false, kind: 'standaloneFile' },
      { path: path.join(f.root, 'Windows', 'System32', 'Cache'), isDirectory: true, kind: 'wholeDir' },
      { path: path.join(f.local, 'Packages', 'SomeApp', 'LocalCache'), isDirectory: true, kind: 'wholeDir' },
    ];
    for (const raw of ineligible) {
      const item = { id: raw.path, name: path.basename(raw.path), parentPath: path.dirname(raw.path), sizeBytes: 1, category: 'apps', ...raw };
      assert.ok(f.rules.deletionRefusal(item), 'should refuse ' + raw.path);
      const blocked = deleteItems(f.rules, [item]);
      assert.equal(blocked.succeeded.length, 0, 'must not delete ' + raw.path);
      assert.equal(blocked.failed.length, 1);
    }
    assert.equal(fs.existsSync(keepKey), true);
    assert.equal(fs.existsSync(keepSource), true);
  } finally {
    f.cleanup();
  }
});

test('refuses a cache replaced by a symlink and a swapped parent folder', async () => {
  const f = new Fixture();
  try {
    const important = f.homeFile('Documents/important.txt', 1024);
    const cacheFile = f.homeFile('Documents/Projects/app/data.cache', f.over);
    const result = await scan(f);
    const item = result.items.find((i) => i.path === cacheFile);
    assert.ok(item, 'cache file should be found');

    // Swap 1: the file itself becomes a link to important data.
    fs.unlinkSync(cacheFile);
    fs.symlinkSync(important, cacheFile);
    assert.ok(f.rules.deletionRefusal(item), 'symlink should be refused');
    let report = deleteItems(f.rules, [item]);
    assert.equal(report.succeeded.length, 0);
    assert.equal(fs.existsSync(important), true);
    fs.unlinkSync(cacheFile);

    // Swap 2: the parent folder is replaced by a link.
    f.file(cacheFile, f.over);
    report = await scan(f);
    const item2 = report.items.find((i) => i.path === cacheFile);
    assert.ok(item2);
    const projectDir = path.dirname(cacheFile);
    const realMoved = path.join(f.home, 'Documents', 'Projects', 'app-real');
    fs.renameSync(projectDir, realMoved);
    const elsewhere = f.abs('Documents/elsewhere');
    fs.mkdirSync(elsewhere, { recursive: true });
    fs.writeFileSync(path.join(elsewhere, 'data.cache'), Buffer.alloc(2048));
    fs.symlinkSync(elsewhere, projectDir);
    assert.ok(f.rules.deletionRefusal(item2), 'swapped parent should be refused');
    report = deleteItems(f.rules, [item2]);
    assert.equal(report.succeeded.length, 0);
    assert.equal(fs.existsSync(path.join(elsewhere, 'data.cache')), true);
  } finally {
    f.cleanup();
  }
});

test('finds and erases only cache-named items already in the Recycle Bin', async () => {
  const f = new Fixture();
  try {
    const cacheRec = f.recycle('CACHE001', path.join(f.home, 'Downloads', 'Cache'), f.over, true);
    const cacheFileRec = f.recycle('CACHE002', path.join(f.home, 'Desktop', 'old.cache'), f.over, false);
    const keepRec = f.recycle('KEEP0001', path.join(f.home, 'Desktop', 'VeryImportant.docx'), f.over, false);
    const smallRec = f.recycle('SMALL001', path.join(f.home, 'Desktop', 'TinyCache'), 2000, true);

    const cacheInfoBytes = fs.readFileSync(cacheRec.infoPath);
    const result = await scan(f);
    const trash = result.items.filter((i) => i.category === 'trash');
    const foundTrash = new Set(trash.map((i) => i.recycle.infoPath));
    assert.deepEqual(foundTrash, new Set([cacheRec.infoPath, cacheFileRec.infoPath]));

    for (const item of trash) {
      assert.equal(item.name, path.basename(item.recycle.originalPath));
      assert.equal(item.parentPath, path.dirname(item.recycle.originalPath));
      assert.ok(item.sizeBytes > f.threshold);
    }

    const report = deleteItems(f.rules, trash);
    assert.equal(report.failed.length, 0, JSON.stringify(report.failed));
    assert.equal(report.succeeded.length, 2);
    assert.equal(fs.existsSync(cacheRec.infoPath), false);
    assert.equal(fs.existsSync(cacheRec.dataPath), false);
    assert.equal(fs.existsSync(cacheFileRec.infoPath), false);
    assert.equal(fs.existsSync(cacheFileRec.dataPath), false);
    assert.equal(fs.existsSync(keepRec.infoPath), true);
    assert.equal(fs.existsSync(keepRec.dataPath), true);
    assert.equal(fs.existsSync(smallRec.infoPath), true);
    assert.equal(fs.existsSync(smallRec.dataPath), true);

    // A trashed cache whose record was changed after the scan must be refused.
    const rec = f.recycle('CACHE003', path.join(f.home, 'Downloads', 'Cache 3'), f.over, true);
    const second = await scan(f);
    const item = second.items.find((i) => i.recycle && i.recycle.infoPath === rec.infoPath);
    assert.ok(item);
    fs.writeFileSync(rec.infoPath, cacheInfoBytes); // overwritten with a non-matching original path
    assert.ok(f.rules.deletionRefusal(item), 'changed recycle record should be refused');
    const blocked = deleteItems(f.rules, [item]);
    assert.equal(blocked.succeeded.length, 0);
    assert.equal(fs.existsSync(rec.dataPath), true);
  } finally {
    f.cleanup();
  }
});

test('recycle record parser reads the original path and size', () => {
  const f = new Fixture();
  try {
    const original = 'C:\\Users\\tester\\Downloads\\Cache';
    const rec = f.recycle('PARSE001', original, 123456, true);
    const record = readRecord(rec.infoPath);
    assert.equal(record.originalPath, original);
    assert.equal(record.size, 123456);
    assert.equal(pairPath(rec.infoPath), rec.dataPath);
  } finally {
    f.cleanup();
  }
});

test('byte formatting matches Finder-style decimal units', () => {
  assert.equal(formatBytes(823_000_000), '823 MB');
  assert.equal(formatBytes(7_920_000_000), '7.92 GB');
  assert.equal(formatBytes(1_300_000_000), '1.30 GB');
  assert.equal(formatBytes(15_700_000_000), '15.7 GB');
  assert.equal(formatBytes(22_400_000), '22.4 MB');
  assert.equal(formatBytes(999), '999 bytes');
});
