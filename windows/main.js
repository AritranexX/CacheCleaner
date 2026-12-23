'use strict';

const { app, BrowserWindow, ipcMain, shell } = require('electron');
const path = require('path');
const fs = require('fs');
const { execFileSync } = require('child_process');

const { CacheRules, defaultFixedDrives } = require('./core/rules');
const { DiskScanner, ScanToken } = require('./core/scanner');
const { deleteItems } = require('./core/deleter');
const { readRecord } = require('./core/recyclebin');

const isSnapshot = process.argv.includes('--snapshots');

let mainWindow = null;
let rules = null;
let activeToken = null;
let scanning = false;
let deleting = false;
let currentItems = new Map();

function currentSid() {
  if (process.platform !== 'win32') return null;
  try {
    const out = execFileSync('whoami', ['/user', '/fo', 'csv', '/nh'], { encoding: 'utf8', timeout: 5000, windowsHide: true });
    const m = out.match(/"(S-1-[0-9\-]+)"/);
    return m ? m[1] : null;
  } catch {
    return null;
  }
}

function buildRules() {
  let fixedDrives = [];
  let recycleBinDirs = [];
  if (process.platform === 'win32') {
    fixedDrives = defaultFixedDrives();
    const sid = currentSid();
    if (sid) {
      recycleBinDirs = fixedDrives.map((drive) => path.win32.join(drive, '$Recycle.Bin', sid));
    }
  }
  return new CacheRules({ fixedDrives, recycleBinDirs, readRecycleRecord: readRecord });
}

function createWindow() {
  const isMac = process.platform === 'darwin';
  const winOptions = {
    width: 1240,
    height: 820,
    useContentSize: true,
    minWidth: 1080,
    minHeight: 720,
    show: false,
    backgroundColor: '#0a1014',
    title: 'CacheCleaner',
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: false,
      spellcheck: false,
    },
  };
  if (isMac) {
    winOptions.titleBarStyle = 'hiddenInset';
  } else {
    winOptions.titleBarStyle = 'hidden';
    winOptions.titleBarOverlay = { color: '#0b1116', symbolColor: '#a7bcc1', height: 36 };
  }
  const win = new BrowserWindow(winOptions);
  win.setMenuBarVisibility(false);
  win.loadFile(path.join(__dirname, 'renderer', 'index.html'), {
    query: isSnapshot ? { snapshot: '1' } : {},
  });
  win.once('ready-to-show', () => {
    if (!isSnapshot) win.show();
  });
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  win.webContents.on('will-navigate', (event) => event.preventDefault());
  win.on('closed', () => {
    if (mainWindow === win) mainWindow = null;
  });
  return win;
}

// MARK: - IPC

function registerIpc() {
  ipcMain.handle('scan:start', async () => {
    if (scanning || deleting) return { started: false };
    scanning = true;
    activeToken = new ScanToken();
    currentItems = new Map();
    const token = activeToken;
    const scanner = new DiskScanner(rules);
    try {
      const result = await scanner.scan({
        progress: (p) => {
          if (mainWindow && !mainWindow.isDestroyed() && !token.cancelled) {
            mainWindow.webContents.send('scan:progress', p);
          }
        },
        isCancelled: () => token.cancelled,
      });
      if (!result.summary.wasCancelled) {
        for (const item of result.items) currentItems.set(item.id, item);
      }
      return { started: true, result };
    } finally {
      if (activeToken === token) {
        activeToken = null;
        scanning = false;
      }
    }
  });

  ipcMain.handle('scan:cancel', () => {
    if (activeToken) activeToken.cancel();
    return true;
  });

  ipcMain.handle('erase', async (_event, ids) => {
    if (scanning || deleting || !Array.isArray(ids)) return { succeeded: [], failed: [], freedBytes: 0 };
    deleting = true;
    try {
      const chosen = ids.map((id) => currentItems.get(id)).filter(Boolean);
      const report = deleteItems(rules, chosen);
      for (const ok of report.succeeded) currentItems.delete(ok.id);
      return report;
    } finally {
      deleting = false;
    }
  });

  ipcMain.handle('app:info', () => ({
    version: app.getVersion(),
    drives: rules.fixedDrives,
  }));

  ipcMain.handle('shell:show-item', (_event, p) => {
    if (typeof p === 'string' && p) shell.showItemInFolder(p);
  });

  ipcMain.handle('shell:open-recycle-bin', () => {
    if (process.platform === 'win32') shell.openPath('shell:RecycleBinFolder');
  });
}

// MARK: - App lifecycle

app.whenReady().then(async () => {
  rules = buildRules();
  registerIpc();
  mainWindow = createWindow();

  if (isSnapshot) {
    const outDir = process.env.CACHECLEANER_SNAPSHOT_DIR || path.join(require('os').tmpdir(), 'cachecleaner-win-snapshots');
    try {
      await require('./tools/snapshot').run(mainWindow, outDir);
      app.exit(0);
    } catch (error) {
      console.error('snapshot failed:', error);
      app.exit(1);
    }
  }
});

app.on('window-all-closed', () => {
  app.quit();
});

app.on('activate', () => {
  if (BrowserWindow.getAllWindows().length === 0) {
    mainWindow = createWindow();
  }
});

// Keep unused imports from being flagged in some bundlers.
void fs;
