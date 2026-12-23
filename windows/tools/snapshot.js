'use strict';

// Off-screen snapshot tool. Renders real UI states to image files on this Mac so the Windows
// interface can be reviewed without screen recording permission.

const fs = require('fs');
const path = require('path');

const HOME = 'C:\\Users\\aritra';
const GB = 1_000_000_000;
const MB = 1_000_000;

function item(id, name, parentPath, bytes, category, extra = {}) {
  return {
    id: 'fixture:' + id,
    path: parentPath + '\\' + name,
    name,
    parentPath,
    isDirectory: true,
    sizeBytes: bytes,
    category,
    kind: category === 'trash' ? 'recycle' : 'wholeDir',
    ...extra,
  };
}

const ITEMS = [
  item('edge-cache', 'Cache', HOME + '\\AppData\\Local\\Microsoft\\Edge\\User Data\\Default', Math.round(7.92 * GB), 'apps'),
  item('discord-cache', 'Cache', HOME + '\\AppData\\Roaming\\discord', Math.round(2.15 * GB), 'apps'),
  item('npm-cache', 'npm-cache', HOME + '\\AppData\\Local', Math.round(1.30 * GB), 'developer'),
  item('code-cache', 'Code Cache', HOME + '\\AppData\\Local\\Google\\Chrome\\User Data\\Default', 889 * MB, 'apps'),
  item('chrome-cache', 'Cache', HOME + '\\AppData\\Local\\Google\\Chrome\\User Data\\Default', 823 * MB, 'apps'),
  item('firefox-cache2', 'cache2', HOME + '\\AppData\\Local\\Mozilla\\Firefox\\Profiles\\x8k2.default-release', 747 * MB, 'apps'),
  item('pip-cache', 'Cache', HOME + '\\AppData\\Local\\pip', 610 * MB, 'developer'),
  item('gpu-cache', 'GPUCache', HOME + '\\AppData\\Local\\Google\\Chrome\\User Data\\Default', 566 * MB, 'apps'),
  item('vite-cache', '.cache', HOME + '\\Projects\\shop', 410 * MB, 'developer'),
  item('yarn-cache', 'Cache', HOME + '\\AppData\\Local\\Yarn', 388 * MB, 'developer'),
  item('recycle-cache', 'Cache', HOME + '\\Downloads', 356 * MB, 'trash', {
    kind: 'recycle',
    recycle: {
      infoPath: 'C:\\$Recycle.Bin\\S-1-5-21-1000\\$IABC123',
      dataPath: 'C:\\$Recycle.Bin\\S-1-5-21-1000\\$RABC123',
      originalPath: HOME + '\\Downloads\\Cache',
    },
  }),
  item('steam-appcache', 'appcache', HOME + '\\AppData\\Roaming\\Steam', 214 * MB, 'apps'),
  item('crx-cache', 'crx_cache', HOME + '\\AppData\\Local\\Google\\GoogleUpdater', 190 * MB, 'apps'),
  item('gradle-caches', 'caches', HOME + '\\.gradle', Math.round(1.84 * GB), 'developer'),
  item('pycache', '__pycache__', HOME + '\\Projects\\api', 71 * MB, 'developer'),
];

const TOTAL = ITEMS.reduce((a, i) => a + i.sizeBytes, 0);
const ALL_IDS = ITEMS.map((i) => i.id);
const DEV = ITEMS.filter((i) => i.category === 'developer');
const DEV_SELECTED = ['gradle-caches', 'npm-cache', 'yarn-cache', 'pip-cache'].map((k) => 'fixture:' + k);
const SUMMARY = {
  directoriesScanned: 284912,
  entriesScanned: 2914882,
  inaccessibleCount: 37,
  elapsed: 9.4,
  wasCancelled: false,
  candidatesConsidered: 2605,
};

const baseProgress = {
  phase: 'discovering',
  directoriesVisited: 184230,
  entriesScanned: 2914882,
  inaccessibleCount: 12,
  candidateCount: 2605,
  measuredCount: 0,
  currentPath: HOME + '\\AppData\\Local\\Microsoft\\Edge\\User Data\\Default\\Cache',
};

const SNAPSHOTS = [
  ['01-results', {
    items: ITEMS, selectedIDs: ALL_IDS, hasCompletedScan: true, summary: SUMMARY,
    progress: { ...baseProgress, phase: 'measuring', measuredCount: 2605, directoriesVisited: 284912, currentPath: '' },
  }],
  ['02-scanning-discovering', {
    items: [], isScanning: true, progress: baseProgress,
  }],
  ['03-scanning-measuring', {
    items: [], isScanning: true,
    progress: {
      ...baseProgress, phase: 'measuring', measuredCount: 1712, candidateCount: 2605,
      directoriesVisited: 261004, entriesScanned: 2914882, currentPath: HOME + '\\.gradle\\caches\\modules-2\\files-2.1',
    },
  }],
  ['04-no-matches', {
    items: ITEMS, selectedIDs: ALL_IDS, hasCompletedScan: true, summary: SUMMARY, searchText: 'photos',
  }],
  ['05-selection', {
    items: ITEMS, selectedIDs: DEV_SELECTED, hasCompletedScan: true, summary: SUMMARY, filter: 'developer',
  }],
  ['06-idle', { items: [] }],
  ['07-all-clear', {
    items: [], hasCompletedScan: true, lastFreedBytes: 12_400_000_000, summary: { ...SUMMARY, elapsed: 8.6 },
  }],
  ['08-confirm', {
    items: ITEMS, selectedIDs: ALL_IDS, hasCompletedScan: true, summary: SUMMARY,
    modal: { type: 'confirm', count: ITEMS.length, bytes: TOTAL },
  }],
  ['09-deleting', {
    items: ITEMS, selectedIDs: ALL_IDS, hasCompletedScan: true, summary: SUMMARY,
    isDeleting: true, deletingCount: ITEMS.length, deletingBytes: TOTAL,
  }],
];

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function run(win, outDir) {
  fs.mkdirSync(outDir, { recursive: true });
  const wc = win.webContents;
  if (wc.isLoading()) {
    await new Promise((resolve) => wc.once('did-finish-load', resolve));
  }
  for (let i = 0; i < 100; i++) {
    const ready = await wc.executeJavaScript('window.__cacheCleanerReady === true');
    if (ready) break;
    await sleep(100);
  }
  await sleep(250);

  const size = win.getContentSize();
  console.log('snapshot window content size:', size[0], 'x', size[1]);

  const written = [];
  for (const [name, snap] of SNAPSHOTS) {
    const state = { homePath: HOME, ...snap };
    await wc.executeJavaScript(`window.__applySnapshot(${JSON.stringify(state)}); true;`);
    await sleep(450);
    const image = await wc.capturePage();
    const png = image.toPNG();
    const jpg = image.toJPEG(88);
    fs.writeFileSync(path.join(outDir, `${name}.png`), png);
    fs.writeFileSync(path.join(outDir, `${name}.jpg`), jpg);
    console.log(`wrote ${name}: ${image.getSize().width}x${image.getSize().height}, png ${Math.round(png.length / 1024)} KB, jpg ${Math.round(jpg.length / 1024)} KB`);
    written.push(name);
  }
  return written;
}

module.exports = { run, ITEMS, TOTAL, DEV };
