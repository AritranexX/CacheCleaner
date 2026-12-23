'use strict';

const fs = require('fs');
const fsp = fs.promises;
const path = require('path');
const { listRecycleCandidates } = require('./recyclebin');

function allocatedBytes(stat) {
  if (typeof stat.blocks === 'number' && stat.blocks > 0) return stat.blocks * 512;
  return Math.max(0, stat.size || 0);
}

function createWorkerPool(concurrency, worker) {
  const queue = [];
  let active = 0;
  let idleResolvers = [];

  function pump() {
    while (active < concurrency && queue.length) {
      const item = queue.shift();
      active++;
      Promise.resolve()
        .then(() => worker(item))
        .catch(() => {})
        .finally(() => {
          active--;
          pump();
        });
    }
    if (active === 0 && queue.length === 0 && idleResolvers.length) {
      const list = idleResolvers;
      idleResolvers = [];
      for (const resolve of list) resolve();
    }
  }

  return {
    add(item) { queue.push(item); pump(); },
    addMany(items) { queue.push(...items); pump(); },
    idle() {
      if (active === 0 && queue.length === 0) return Promise.resolve();
      return new Promise((resolve) => idleResolvers.push(resolve));
    },
  };
}

class ScanToken {
  constructor() { this.cancelled = false; }
  cancel() { this.cancelled = true; }
}

class DiskScanner {
  constructor(rules) {
    this.rules = rules;
  }

  // Finds caches over the threshold. This only reads the disk. Nothing is changed.
  async scan({ progress, isCancelled } = {}) {
    const rules = this.rules;
    const started = Date.now();
    const cancelled = isCancelled || (() => false);
    const report = typeof progress === 'function' ? progress : () => {};
    const workerCount = Math.max(2, Math.min(8, (require('os').cpus() || []).length || 4));

    const state = {
      phase: 'discovering',
      directoriesVisited: 0,
      entriesScanned: 0,
      inaccessibleCount: 0,
      candidateCount: 0,
      measuredCount: 0,
      currentPath: rules.fixedDrives[0] || rules.homePath,
    };
    let lastEmit = 0;
    const emit = (force = false) => {
      const now = Date.now();
      if (!force && now - lastEmit < 75) return;
      lastEmit = now;
      report({ ...state });
    };
    emit(true);

    const candidates = [];

    const addCandidate = (c) => {
      candidates.push(c);
      state.candidateCount = candidates.length;
    };

    // MARK: - Recycle Bin folder
    const scanRecycleRoot = async (root) => {
      state.directoriesVisited++;
      state.currentPath = root;
      emit();
      let entries;
      try {
        entries = await fsp.readdir(root, { withFileTypes: true });
      } catch {
        if (!cancelled()) state.inaccessibleCount++;
        return;
      }
      for (const entry of entries) {
        if (cancelled()) return;
        const child = rules.t.join(root, entry.name);
        if (!rules.isRecycleBinDir(child)) continue;
        state.directoriesVisited++;
        const found = listRecycleCandidates(rules, child);
        state.entriesScanned += found.length;
        for (const rec of found) {
          if (cancelled()) return;
          addCandidate({
            kind: 'recycle',
            path: rec.originalPath,
            name: rec.originalName,
            parentPath: rec.originalParent,
            isDirectory: rec.isDirectory,
            category: 'trash',
            recycle: { infoPath: rec.infoPath, dataPath: rec.dataPath, originalPath: rec.originalPath },
            knownSize: null,
            recycleKnown: rec.sizeBytes,
          });
        }
      }
    };

    // MARK: - Cache container (for example INetCache): direct children only
    const scanCacheContainer = async (container) => {
      let entries;
      try {
        entries = await fsp.readdir(container, { withFileTypes: true });
      } catch {
        if (!cancelled()) state.inaccessibleCount++;
        return;
      }
      state.entriesScanned += entries.length;
      for (const entry of entries) {
        if (cancelled()) return;
        const child = rules.t.join(container, entry.name);
        let st;
        try {
          st = await fsp.lstat(child);
        } catch {
          state.inaccessibleCount++;
          continue;
        }
        if (st.isSymbolicLink()) continue;
        if (!st.isDirectory() && !st.isFile()) continue;
        const isDirectory = st.isDirectory();
        if (!rules.isEligibleContainerChild(container, child, entry.name, isDirectory)) continue;
        if (!rules.canPotentiallyRemove(child)) continue;
        addCandidate({
          kind: 'containerChild',
          path: child,
          name: entry.name,
          parentPath: container,
          isDirectory,
          category: rules.categoryFor(child, 'containerChild'),
          knownSize: isDirectory ? null : allocatedBytes(st),
        });
      }
    };

    // MARK: - Discovery
    const processDir = async ({ dir, rootDev }) => {
      if (cancelled()) return;
      state.directoriesVisited++;
      state.currentPath = dir;

      if (rules.isRecycleRoot(dir)) {
        await scanRecycleRoot(dir);
        emit();
        return;
      }

      let entries;
      try {
        entries = await fsp.readdir(dir, { withFileTypes: true });
      } catch {
        if (!cancelled()) state.inaccessibleCount++;
        emit();
        return;
      }
      state.entriesScanned += entries.length;

      for (const entry of entries) {
        if (cancelled()) return;
        const name = entry.name;
        const child = rules.t.join(dir, name);
        let st;
        try {
          st = await fsp.lstat(child);
        } catch (err) {
          if (err && (err.code === 'EACCES' || err.code === 'EPERM')) state.inaccessibleCount++;
          continue;
        }
        if (st.isSymbolicLink()) continue;

        if (st.isDirectory()) {
          // Never cross into another volume mounted inside this drive (junctions or mount points).
          if (rootDev !== undefined && st.dev !== rootDev) continue;
          if (rules.isRecycleRoot(child)) {
            pool.add({ dir: child, rootDev });
            continue;
          }
          if (rules.shouldSkipSubtree(child, name)) continue;
          if (rules.isCacheContainer(child)) {
            await scanCacheContainer(child);
            continue;
          }
          if (rules.isWholeDirectoryCandidate(child, name)) {
            if (rules.canPotentiallyRemove(child)) {
              addCandidate({
                kind: 'wholeDir',
                path: child,
                name,
                parentPath: dir,
                isDirectory: true,
                category: rules.categoryFor(child, 'wholeDir'),
                knownSize: null,
              });
            }
            continue;
          }
          pool.add({ dir: child, rootDev });
        } else if (st.isFile()) {
          if (rules.isEligibleStandaloneFile(child, name) && rules.canPotentiallyRemove(child)) {
            addCandidate({
              kind: 'standaloneFile',
              path: child,
              name,
              parentPath: dir,
              isDirectory: false,
              category: rules.categoryFor(child, 'standaloneFile'),
              knownSize: allocatedBytes(st),
            });
          }
        }
      }
      emit();
    };

    const pool = createWorkerPool(workerCount, processDir);

    // Start from every fixed drive. Each drive gets its own device id for the mount guard.
    const roots = [];
    for (const drive of rules.fixedDrives) {
      try {
        const st = await fsp.lstat(drive);
        if (st.isDirectory()) roots.push({ dir: drive, rootDev: st.dev });
      } catch {
        // The drive is not ready; skip it.
      }
    }
    if (roots.length === 0) roots.push({ dir: rules.homePath, rootDev: undefined });
    pool.addMany(roots);
    await pool.idle();

    emit(true);
    if (cancelled()) {
      return { items: [], summary: this.makeSummary(state, started, true) };
    }

    // MARK: - Measuring
    state.phase = 'measuring';
    state.measuredCount = 0;
    emit(true);

    const sizes = new Array(candidates.length).fill(0);
    const measured = new Array(candidates.length).fill(false);
    let fileDone = 0;
    for (let i = 0; i < candidates.length; i++) {
      if (candidates[i].knownSize !== null) {
        sizes[i] = candidates[i].knownSize;
        measured[i] = true;
        fileDone++;
      }
    }
    state.measuredCount = fileDone;

    const addBytes = async (index, target, rootDev) => {
      if (cancelled()) return;
      state.directoriesVisited++;
      state.currentPath = target;
      let entries;
      try {
        entries = await fsp.readdir(target, { withFileTypes: true });
      } catch {
        if (!cancelled()) state.inaccessibleCount++;
        return;
      }
      state.entriesScanned += entries.length;
      for (const entry of entries) {
        if (cancelled()) return;
        const child = rules.t.join(target, entry.name);
        let st;
        try {
          st = await fsp.lstat(child);
        } catch {
          continue;
        }
        if (st.isSymbolicLink()) continue;
        if (st.isFile()) {
          sizes[index] += allocatedBytes(st);
        } else if (st.isDirectory()) {
          if (rootDev !== undefined && st.dev !== rootDev) continue;
          measurePool.add({ index, target: child, rootDev });
        }
      }
      emit();
    };

    const measurePool = createWorkerPool(workerCount, async (work) => {
      await addBytes(work.index, work.target, work.rootDev);
    });

    const rootDevByIndex = new Map();
    for (let i = 0; i < candidates.length; i++) {
      const c = candidates[i];
      if (c.knownSize !== null) { measured[i] = true; continue; }
      let target = c.path;
      let check = target;
      if (c.kind === 'recycle') {
        target = c.recycle.dataPath;
        check = target;
      }
      let rootDev;
      try {
        const st = await fsp.lstat(check);
        rootDev = c.isDirectory ? st.dev : undefined;
      } catch {
        continue;
      }
      rootDevByIndex.set(i, rootDev);
      if (c.isDirectory) {
        measurePool.add({ index: i, target, rootDev });
      } else {
        // A file candidate that was created after discovery (recycle records know their size).
        try {
          const st = await fsp.lstat(target);
          sizes[i] = allocatedBytes(st);
        } catch { /* treat as 0 */ }
        measured[i] = true;
      }
    }

    await measurePool.idle();

    if (cancelled()) {
      return { items: [], summary: this.makeSummary(state, started, true) };
    }

    state.measuredCount = candidates.length;
    state.currentPath = '';
    emit(true);

    const items = [];
    for (let i = 0; i < candidates.length; i++) {
      const c = candidates[i];
      let size;
      if (c.kind === 'recycle') {
        // The $I record has the original size. Use it when it is larger than what we measured.
        size = Math.max(sizes[i], c.recycleKnown || 0);
      } else if (c.isDirectory) {
        size = sizes[i];
      } else {
        size = c.knownSize !== null ? c.knownSize : sizes[i];
      }
      if (!(size > rules.thresholdBytes)) continue;
      const item = {
        id: c.kind === 'recycle' ? 'recycle:' + c.recycle.infoPath : c.path,
        path: c.path,
        name: c.name,
        parentPath: c.parentPath,
        isDirectory: c.isDirectory,
        sizeBytes: size,
        category: c.category,
        kind: c.kind,
      };
      if (c.kind === 'recycle') {
        item.recycle = c.recycle;
        item.trashRoot = rules.t.dirname(c.recycle.infoPath);
      }
      items.push(item);
    }
    items.sort((a, b) => (b.sizeBytes - a.sizeBytes) || a.path.localeCompare(b.path));

    return {
      items,
      summary: this.makeSummary(state, started, false),
    };
  }

  makeSummary(state, started, wasCancelled) {
    return {
      directoriesScanned: state.directoriesVisited,
      entriesScanned: state.entriesScanned,
      inaccessibleCount: state.inaccessibleCount,
      elapsed: (Date.now() - started) / 1000,
      wasCancelled,
      candidatesConsidered: state.candidateCount,
    };
  }
}

module.exports = { DiskScanner, ScanToken };
