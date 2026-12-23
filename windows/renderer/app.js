'use strict';

(() => {
  const api = window.cacheCleaner;
  const params = new URLSearchParams(location.search);
  const isSnapshot = params.get('snapshot') === '1';

  const ICONS = {
    grid: '<svg viewBox="0 0 24 24" fill="currentColor"><rect x="4" y="4" width="7" height="7" rx="1.6"/><rect x="13" y="4" width="7" height="7" rx="1.6"/><rect x="4" y="13" width="7" height="7" rx="1.6"/><rect x="13" y="13" width="7" height="7" rx="1.6"/></svg>',
    layers: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linejoin="round"><path d="M12 4l8 4-8 4-8-4 8-4z"/><path d="M4 12l8 4 8-4"/><path d="M4 16l8 4 8-4"/></svg>',
    hammer: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M13.5 6.5l4 4M6 18l7.8-7.8"/><path d="M12 4.5l7.5 7.5-2.6 2.6-7.5-7.5z" fill="currentColor" stroke="none"/></svg>',
    trash: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4.5 7h15M9.5 7V5h5v2M6.5 7l.8 12h9.4l.8-12M10 11v5M14 11v5"/></svg>',
    check: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>',
    dash: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="3.4" stroke-linecap="round"><path d="M6 12h12"/></svg>',
    sparkles: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M11 3l1.6 4.2L17 8.8l-4.4 1.6L11 14.6 9.4 10.4 5 8.8l4.4-1.6L11 3zM18 14l.8 2 2 .8-2 .8-.8 2-.8-2-2-.8 2-.8.8-2z"/></svg>',
    stop: '<svg viewBox="0 0 24 24" fill="currentColor"><rect x="6" y="6" width="12" height="12" rx="2"/></svg>',
    refresh: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M19 12a7 7 0 11-2.1-5M19 4v4.5h-4.5"/></svg>',
    search: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><circle cx="11" cy="11" r="6.5"/><path d="M16 16l4 4"/></svg>',
    folder: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M3 6a2 2 0 012-2h4.2l2 2H19a2 2 0 012 2v9a2 2 0 01-2 2H5a2 2 0 01-2-2V6z"/></svg>',
    lock: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="5" y="11" width="14" height="9" rx="2"/><path d="M8 11V8a4 4 0 018 0v3"/></svg>',
    warn: '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 3l10 18H2L12 3zm-1 7v5h2v-5h-2zm0 7v2h2v-2h-2z"/></svg>',
    undo: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12a7 7 0 117 7M5 12V7M5 12h5"/></svg>',
    external: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 17L17 7M9 7h8v8"/></svg>',
  };

  const FILTERS = [
    { id: 'all', title: 'All caches', icon: 'grid' },
    { id: 'apps', title: 'App caches', icon: 'layers' },
    { id: 'developer', title: 'Developer', icon: 'hammer' },
    { id: 'trash', title: 'Recycle Bin', icon: 'trash' },
  ];
  const CATEGORY_LABEL = { apps: 'App cache', developer: 'Developer', trash: 'Recycle Bin' };
  const CATEGORY_ICON = { apps: 'layers', developer: 'hammer', trash: 'trash' };

  const state = {
    items: [],
    selected: new Set(),
    isScanning: false,
    isStopping: false,
    isDeleting: false,
    progress: { phase: 'discovering', directoriesVisited: 0, entriesScanned: 0, inaccessibleCount: 0, candidateCount: 0, measuredCount: 0, currentPath: '' },
    summary: null,
    hasCompletedScan: false,
    lastAttemptWasCancelled: false,
    filter: 'all',
    searchText: '',
    failed: new Map(),
    lastFreedBytes: 0,
    deletingCount: 0,
    deletingBytes: 0,
    modal: null,
    toast: null,
  };
  let toastTimer = null;

  const $ = (id) => document.getElementById(id);

  // ---------- formatting ----------

  function fmtBytes(n) {
    if (!Number.isFinite(n) || n < 0) n = 0;
    if (n < 1000) return `${Math.round(n)} bytes`;
    const units = ['KB', 'MB', 'GB', 'TB'];
    let value = n / 1000;
    let unit = 0;
    while (value >= 1000 && unit < units.length - 1) { value /= 1000; unit++; }
    const digits = value >= 100 ? 0 : value >= 10 ? 1 : 2;
    return `${value.toFixed(digits)} ${units[unit]}`;
  }
  function fmtCount(n) { return Number(n || 0).toLocaleString('en-US'); }
  function fmtDuration(s) {
    s = Math.max(0, Number(s) || 0);
    if (s < 60) return `${s.toFixed(1)} s`;
    return `${Math.floor(s / 60)} min ${Math.round(s % 60)} s`;
  }
  let homePath = 'C:\\Users\\User';
  function shortPath(p) {
    const sep = p.includes('\\') ? '\\' : '/';
    const home = homePath.replace(/[\\/]+$/, '');
    if (home && (p === home || p.startsWith(home + sep))) return '~' + (p.slice(home.length) || sep);
    return p;
  }
  function esc(s) {
    return String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  // ---------- derived ----------

  function query() { return state.searchText.trim().toLowerCase(); }
  function isFiltering() { return state.filter !== 'all' || query().length > 0; }
  function categoryOf(item) { return item.category; }
  function filteredItems() {
    const q = query();
    return state.items.filter((item) => {
      if (state.filter !== 'all' && categoryOf(item) !== state.filter) return false;
      if (!q) return true;
      return item.name.toLowerCase().includes(q)
        || item.path.toLowerCase().includes(q)
        || (item.parentPath || '').toLowerCase().includes(q);
    });
  }
  function countFor(filterId) {
    if (filterId === 'all') return state.items.length;
    return state.items.filter((i) => i.category === filterId).length;
  }
  function totalBytes() { return state.items.reduce((a, i) => a + i.sizeBytes, 0); }
  function selectedVisible() {
    const visible = filteredItems();
    return visible.filter((i) => state.selected.has(i.id));
  }
  function filteredBytes() { return filteredItems().reduce((a, i) => a + i.sizeBytes, 0); }
  function sumBytes(list) { return list.reduce((a, i) => a + i.sizeBytes, 0); }
  function allVisibleSelected() { const v = filteredItems(); return v.length > 0 && v.every((i) => state.selected.has(i.id)); }
  function someVisibleSelected() { const v = filteredItems(); return v.some((i) => state.selected.has(i.id)) && !allVisibleSelected(); }

  // ---------- render: sidebar ----------

  function renderFilters() {
    $('filters').innerHTML = FILTERS.map((f) => `
      <button class="filter ${state.filter === f.id ? 'active' : ''}" data-filter="${f.id}" type="button">
        ${ICONS[f.icon]}
        <span class="filter-name">${f.title}</span>
        <span class="filter-count">${countFor(f.id)}</span>
      </button>`).join('');
  }

  // ---------- render: header ----------

  function headerCopy() {
    if (state.isScanning) return {
      title: 'Finding caches worth clearing.',
      sub: 'Checking your drives. Only caches are listed.',
    };
    if (state.summary && state.summary.wasCancelled) return {
      title: 'Scan stopped. Nothing changed.',
      sub: 'Your files were not changed. Start a new scan when you are ready.',
    };
    if (state.hasCompletedScan) {
      if (state.items.length === 0) {
        if (state.lastFreedBytes > 0) return { title: `All clear. ${fmtBytes(state.lastFreedBytes)} freed.`, sub: 'No caches over 20 MB remain. Apps rebuild what they need.' };
        return { title: 'No caches over 20 MB found.', sub: 'Nothing over 20 MB to clear. Smaller caches are left alone.' };
      }
      return { title: `${fmtBytes(totalBytes())} of caches found.`, sub: 'Pick what to erase. Everything here is a cache over 20 MB.' };
    }
    return { title: 'Find caches worth clearing.', sub: 'Scans your drives for caches over 20 MB. System files stay protected.' };
  }

  function renderHeader() {
    const copy = headerCopy();
    $('title').textContent = copy.title;
    $('subtitle').textContent = copy.sub;
    const btn = $('scanBtn');
    let label, icon;
    if (state.isScanning) { label = state.isStopping ? 'Stopping…' : 'Stop scan'; icon = state.isStopping ? null : ICONS.stop; }
    else if (state.hasCompletedScan || state.lastAttemptWasCancelled) { label = 'Scan again'; icon = ICONS.refresh; }
    else { label = 'Scan now'; icon = ICONS.sparkles; }
    btn.innerHTML = `${icon || ''}<span>${label}</span>`;
    btn.className = `btn primary${state.isScanning ? ' secondary' : ''}`;
    btn.disabled = state.isDeleting || (state.isScanning && state.isStopping);
  }

  // ---------- render: stats ----------

  function renderStats() {
    const scanning = state.isScanning;
    const items = state.items;
    const visible = filteredItems();
    const chosen = selectedVisible();
    const filtering = isFiltering();

    const sel = $('selValue');
    if (scanning || items.length === 0 || (filtering && visible.length === 0)) sel.textContent = '—';
    else sel.textContent = fmtBytes(sumBytes(chosen));

    let foot;
    if (scanning) foot = state.progress.phase === 'discovering' ? 'Looking for caches…' : 'Measuring sizes…';
    else if (items.length === 0) foot = state.hasCompletedScan ? 'No caches to select' : state.lastAttemptWasCancelled ? 'Scan stopped' : 'Nothing selected';
    else if (filtering) {
      if (visible.length === 0) foot = 'No caches shown';
      else if (chosen.length === 0) foot = `None of ${visible.length} shown selected`;
      else foot = `${chosen.length} of ${visible.length} shown caches selected`;
    } else foot = `${chosen.length} of ${items.length} caches selected`;
    $('selFoot').textContent = foot;

    let fraction = 0;
    if (!scanning) {
      const denom = filtering ? filteredBytes() : totalBytes();
      if (denom > 0) fraction = Math.min(1, sumBytes(chosen) / denom);
    }
    $('selTrack').style.width = `${(fraction * 100).toFixed(1)}%`;

    $('foundValue').textContent = scanning ? '—' : fmtCount(items.length);
    let foundFoot;
    if (scanning) foundFoot = state.progress.phase === 'discovering' ? 'Looking for caches…' : `Weighing ${fmtCount(state.progress.candidateCount)} candidates…`;
    else if (items.length === 0) foundFoot = state.hasCompletedScan ? 'None over 20 MB' : state.lastAttemptWasCancelled ? 'Scan stopped early' : 'Not scanned';
    else foundFoot = `${fmtBytes(totalBytes())} on disk`;
    $('foundFoot').textContent = foundFoot;

    const s = state.summary;
    $('coverValue').textContent = scanning ? fmtCount(state.progress.directoriesVisited) : s ? fmtCount(s.directoriesScanned) : '—';
    let coverFoot;
    if (scanning) coverFoot = `${fmtCount(state.progress.entriesScanned)} entries checked`;
    else if (!s) coverFoot = 'Not scanned yet';
    else if (s.wasCancelled) coverFoot = `Stopped early · ${fmtDuration(s.elapsed)}`;
    else {
      const parts = [`${fmtCount(s.entriesScanned)} entries`, fmtDuration(s.elapsed)];
      if (s.inaccessibleCount > 0) parts.push(`${s.inaccessibleCount} protected`);
      coverFoot = parts.join(' · ');
    }
    $('coverFoot').textContent = coverFoot;
  }

  // ---------- render: panel ----------

  function rowHTML(item) {
    const selected = state.selected.has(item.id);
    const failure = state.failed.get(item.id);
    return `
      <div class="row ${selected ? 'selected' : ''} ${failure ? 'error' : ''}" data-action="toggle" data-id="${esc(item.id)}" title="${esc(item.path)}">
        <button class="check ${selected ? 'on' : ''}" data-action="toggle" data-id="${esc(item.id)}" type="button" ${state.isDeleting ? 'disabled' : ''} aria-label="${selected ? 'Deselect' : 'Select'} ${esc(item.name)}">${ICONS.check}</button>
        <div class="tile ${item.category}">${ICONS[CATEGORY_ICON[item.category] || 'layers']}</div>
        <div class="row-meta">
          <div class="row-name">${esc(item.name)}${failure ? `<span class="warn">${ICONS.warn}</span>` : ''}</div>
          <div class="row-path" title="${failure ? esc(failure) : esc(item.path)}">${esc(failure ? failure : shortPath(item.parentPath || ''))}</div>
        </div>
        <span class="badge ${item.category}">${CATEGORY_LABEL[item.category] || 'Cache'}</span>
        <div class="row-size">${fmtBytes(item.sizeBytes)}</div>
      </div>`;
  }

  function scanningHTML() {
    return `
      <div class="center-state">
        <div class="radar">
          <div class="halo"></div>
          <div class="orbit"></div>
          <div class="ring r1"></div><div class="ring r2"></div><div class="ring r3"></div>
          <div class="core">${ICONS.sparkles}</div>
        </div>
        <div class="center-title" id="scanTitle">Checking every folder.</div>
        <div class="center-msg" id="scanSub">Looking for caches on your drives. Files are not changed.</div>
        <div class="scan-progress-wrap">
          <div class="track"><div class="track-fill" id="progTrack"></div></div>
          <div class="scan-progress-row"><span id="progCaption">Scanning the drives</span><b id="progDetail">0 spotted</b></div>
        </div>
        <div class="scan-metrics">
          <div class="scan-metric"><div class="m-label">FOLDERS</div><div class="m-value" id="mFolders">0</div></div>
          <div class="metric-div"></div>
          <div class="scan-metric"><div class="m-label">ENTRIES CHECKED</div><div class="m-value" id="mEntries">0</div></div>
          <div class="metric-div"></div>
          <div class="scan-metric"><div class="m-label">CANDIDATES</div><div class="m-value" id="mCandidates">0</div></div>
        </div>
        <div class="scan-path">${ICONS.folder}<span id="scanPath"></span></div>
      </div>`;
  }

  function updateScanText() {
    if ($('panelBody').dataset.mode !== 'scanning') return;
    const p = state.progress;
    const stopping = state.isStopping;
    $('scanTitle').textContent = stopping ? 'Stopping safely.' : p.phase === 'discovering' ? 'Checking every folder.' : 'Weighing what we found.';
    $('scanSub').textContent = stopping
      ? 'Finishing the current folder. Nothing on your PC has been changed.'
      : p.phase === 'discovering'
        ? 'Looking for caches on your drives. Files are not changed.'
        : 'Adding up real disk usage. Only caches over 20 MB will be listed.';
    $('progCaption').textContent = stopping ? 'Stopping' : p.phase === 'discovering' ? 'Scanning the drives' : `Measuring ${fmtCount(p.candidateCount)} cache locations`;
    $('progDetail').textContent = p.phase === 'discovering' ? `${fmtCount(p.candidateCount)} spotted` : `${fmtCount(p.measuredCount)} of ${fmtCount(p.candidateCount)}`;
    $('mFolders').textContent = fmtCount(p.directoriesVisited);
    $('mEntries').textContent = fmtCount(p.entriesScanned);
    $('mCandidates').textContent = fmtCount(p.candidateCount);
    $('scanPath').textContent = shortPath(p.currentPath || '');
    $('scanCaption').textContent = stopping ? 'Finishing the current folder…' : p.phase === 'discovering' ? 'Checking folders' : 'Measuring caches';
    const track = $('progTrack');
    if (p.phase === 'measuring') {
      track.classList.remove('indeterminate');
      const total = p.candidateCount;
      const pct = total > 0 ? Math.min(100, (p.measuredCount / total) * 100) : 100;
      track.style.width = `${pct.toFixed(1)}%`;
    } else {
      track.classList.add('indeterminate');
      track.style.width = '';
    }
  }

  function emptyHTML(kind) {
    const data = {
      idle: {
        art: '', icon: 'sparkles', tint: '',
        title: 'Ready when you are.',
        msg: 'Scan every fixed drive for caches using more than 20 MB. Nothing changes until you confirm.',
        btn: 'Scan now', btnIcon: 'sparkles', btnClass: 'primary',
      },
      stopped: {
        art: 'orange', icon: 'stop', tint: 'orange',
        title: 'Scan stopped.',
        msg: 'No files were changed. Start a new scan to see all caches over 20 MB.',
        btn: 'Scan again', btnIcon: 'refresh', btnClass: 'primary',
      },
      noneFound: {
        art: '', icon: 'check', tint: '',
        title: 'Nothing to clean.',
        msg: 'No caches over 20 MB were found. Smaller caches are left alone.',
        btn: 'Scan again', btnIcon: 'refresh', btnClass: 'secondary',
      },
      allClear: {
        art: '', icon: 'check', tint: '',
        title: 'All clear.',
        msg: `You freed ${fmtBytes(state.lastFreedBytes)}. No caches over 20 MB remain. Apps rebuild caches when they need them.`,
        btn: 'Scan again', btnIcon: 'refresh', btnClass: 'secondary',
      },
    }[kind];
    return `
      <div class="center-state">
        <div class="art ${data.art}">
          ${kind === 'idle' || kind === 'stopped' ? '<div class="art-glow"></div>' : ''}
          <div class="art-circle">${ICONS[data.icon]}</div>
        </div>
        <div class="center-title">${data.title}</div>
        <div class="center-msg">${esc(data.msg)}</div>
        <button class="btn ${data.btnClass === 'primary' ? 'primary' : 'secondary'}" data-action="empty-scan" type="button" style="margin-top:16px;height:36px;font-size:12.5px">${ICONS[data.btnIcon]}<span>${data.btn}</span></button>
      </div>`;
  }

  function noMatchHTML() {
    return `
      <div class="center-state">
        <div class="art small"><div class="art-circle">${ICONS.search}</div></div>
        <div class="center-title" style="font-size:19px;margin-top:14px">No caches match this view.</div>
        <div class="center-msg">Try a different search or show every category.</div>
        <button class="link-btn" data-action="clear-filters" type="button">${ICONS.undo}Show all caches</button>
      </div>`;
  }

  function renderPanel() {
    const body = $('panelBody');
    const titleEl = $('panelTitle');
    const countPill = $('countPill');
    const livePill = $('livePill');
    const caption = $('scanCaption');
    const searchBox = $('searchBox');
    const eraseBtn = $('eraseBtn');

    if (state.isScanning) {
      titleEl.textContent = 'Scanning the drives';
      countPill.style.display = 'none';
      livePill.style.display = 'inline-block';
      caption.style.display = 'inline';
      searchBox.style.display = 'none';
      eraseBtn.style.display = 'none';
      if (body.dataset.mode !== 'scanning') {
        body.dataset.mode = 'scanning';
        body.innerHTML = scanningHTML();
      }
      updateScanText();
      return;
    }

    livePill.style.display = 'none';
    titleEl.textContent = 'Caches to review';
    countPill.style.display = 'inline-block';

    if (state.items.length === 0) {
      caption.style.display = 'none';
      searchBox.style.display = 'none';
      eraseBtn.style.display = 'none';
      countPill.textContent = '0';
      countPill.classList.add('dim');
      const kind = state.lastAttemptWasCancelled ? 'stopped' : state.hasCompletedScan ? (state.lastFreedBytes > 0 ? 'allClear' : 'noneFound') : 'idle';
      if (body.dataset.mode !== `empty-${kind}`) {
        body.dataset.mode = `empty-${kind}`;
        body.innerHTML = emptyHTML(kind);
      }
      return;
    }

    countPill.classList.remove('dim');
    countPill.textContent = String(state.items.length);
    caption.style.display = 'none';
    searchBox.style.display = 'flex';
    eraseBtn.style.display = 'inline-flex';
    searchBox.classList.toggle('has-text', state.searchText.length > 0);

    const visible = filteredItems();
    const chosen = selectedVisible();

    if (chosen.length === 0) {
      eraseBtn.innerHTML = `<span>${isFiltering() && visible.length === 0 ? 'No caches shown' : 'Select caches to erase'}</span>`;
    } else {
      eraseBtn.innerHTML = `${ICONS.trash}<span>Erase ${chosen.length} · ${fmtBytes(sumBytes(chosen))}</span>`;
    }
    eraseBtn.disabled = chosen.length === 0 || state.isDeleting;

    if (visible.length === 0) {
      if (body.dataset.mode !== 'nomatch') {
        body.dataset.mode = 'nomatch';
        body.innerHTML = noMatchHTML();
      }
      return;
    }

    const scrollTop = body.querySelector('.scroll') ? body.querySelector('.scroll').scrollTop : 0;
    const mode = body.dataset.mode;
    if (mode !== 'list') {
      body.dataset.mode = 'list';
      body.innerHTML = `
        <div class="list-col">
          <button class="check ${allVisibleSelected() ? 'on' : someVisibleSelected() ? 'mixed' : ''}" data-action="select-all" type="button" aria-label="Select all shown caches">${someVisibleSelected() ? ICONS.dash : ICONS.check}</button>
          <span class="col-label">${allVisibleSelected() ? 'Deselect all shown' : 'Select all shown'}</span>
          <span class="col-spacer"></span>
          <span class="col-size">SIZE ON DISK</span>
        </div>
        <div class="scroll"></div>`;
    } else {
      // Update the header row in place.
      const colCheck = body.querySelector('[data-action="select-all"]');
      if (colCheck) {
        colCheck.className = `check ${allVisibleSelected() ? 'on' : someVisibleSelected() ? 'mixed' : ''}`;
        colCheck.innerHTML = someVisibleSelected() ? ICONS.dash : ICONS.check;
        colCheck.disabled = state.isDeleting;
        const label = body.querySelector('.col-label');
        if (label) label.textContent = allVisibleSelected() ? 'Deselect all shown' : 'Select all shown';
      }
    }
    const scroll = body.querySelector('.scroll');
    scroll.innerHTML = visible.map(rowHTML).join('');
    scroll.scrollTop = scrollTop;
  }

  function renderOverlay() {
    const overlay = $('overlay');
    if (!state.isDeleting) { overlay.classList.remove('show'); overlay.innerHTML = ''; return; }
    overlay.innerHTML = `
      <div class="overlay-card">
        <div class="spinner"></div>
        <div class="overlay-title">Erasing ${state.deletingCount} ${state.deletingCount === 1 ? 'cache' : 'caches'}…</div>
        <div class="overlay-sub">${fmtBytes(state.deletingBytes)} · permanently, skipping the Recycle Bin</div>
      </div>`;
    overlay.classList.add('show');
  }

  function renderModal() {
    const root = $('modal');
    const m = state.modal;
    if (!m) { root.classList.remove('show'); root.innerHTML = ''; return; }
    if (m.type === 'confirm') {
      const noun = m.count === 1 ? 'cache' : 'caches';
      root.innerHTML = `
        <div class="modal" role="dialog" aria-modal="true">
          <h2>Erase ${m.count} ${noun} permanently?</h2>
          <p>This removes ${fmtBytes(m.bytes)} from your PC and skips the Recycle Bin. Apps rebuild caches when they need them.</p>
          <div class="modal-actions">
            <button class="modal-btn" data-modal-action="cancel" type="button">Cancel</button>
            <button class="modal-btn danger" data-modal-action="confirm" type="button">Erase Permanently</button>
          </div>
        </div>`;
    } else if (m.type === 'failures') {
      const title = m.succeededCount === 0 ? 'Caches were not erased' : 'Some caches were not erased';
      const parts = [];
      if (m.succeededCount > 0) parts.push(`${m.succeededCount} ${m.succeededCount === 1 ? 'cache was' : 'caches were'} erased.`);
      const first = m.failures[0];
      if (first) parts.push(`${shortPath(first.path)}\n${first.reason}`);
      if (m.failures.length > 1) {
        const rest = m.failures.length - 1;
        parts.push(`${rest} more ${rest === 1 ? 'item' : 'items'} could not be erased.`);
      }
      root.innerHTML = `
        <div class="modal" role="dialog" aria-modal="true">
          <h2>${title}</h2>
          <p>${esc(parts.join('\n\n')).replace(/\n/g, '<br/>')}</p>
          <div class="modal-actions">
            <button class="modal-btn" data-modal-action="close" type="button">OK</button>
          </div>
        </div>`;
    }
    root.classList.add('show');
  }

  function renderToast() {
    const t = $('toast');
    if (!state.toast) { t.classList.remove('show'); return; }
    t.textContent = state.toast.text;
    t.classList.add('show');
  }

  function renderAll() {
    renderFilters();
    renderHeader();
    renderStats();
    renderPanel();
    renderOverlay();
    renderModal();
    renderToast();
  }

  // ---------- actions ----------

  function resetProgress() {
    state.progress = { phase: 'discovering', directoriesVisited: 0, entriesScanned: 0, inaccessibleCount: 0, candidateCount: 0, measuredCount: 0, currentPath: '' };
  }

  async function startScan() {
    if (state.isScanning || state.isDeleting) return;
    resetProgress();
    state.items = [];
    state.selected = new Set();
    state.summary = null;
    state.hasCompletedScan = false;
    state.lastAttemptWasCancelled = false;
    state.isStopping = false;
    state.isScanning = true;
    state.failed = new Map();
    state.lastFreedBytes = 0;
    state.modal = null;
    renderAll();
    try {
      const reply = await api.scanStart();
      finishScan(reply && reply.result);
    } catch (error) {
      finishScan({ items: [], summary: { directoriesScanned: 0, entriesScanned: 0, inaccessibleCount: 0, elapsed: 0, wasCancelled: false, candidatesConsidered: 0 } });
      showToast('The scan could not finish.', 'info');
    }
  }

  function finishScan(result) {
    state.isScanning = false;
    state.isStopping = false;
    if (!result) { state.lastAttemptWasCancelled = true; state.hasCompletedScan = false; state.items = []; renderAll(); return; }
    state.summary = result.summary;
    if (result.summary && result.summary.wasCancelled) {
      state.items = [];
      state.selected = new Set();
      state.hasCompletedScan = false;
      state.lastAttemptWasCancelled = true;
    } else {
      state.items = result.items || [];
      state.selected = new Set(state.items.map((i) => i.id));
      state.hasCompletedScan = true;
      state.lastAttemptWasCancelled = false;
      state.progress = {
        ...state.progress,
        phase: 'measuring',
        directoriesVisited: result.summary.directoriesScanned,
        entriesScanned: result.summary.entriesScanned,
        candidateCount: result.summary.candidatesConsidered,
        measuredCount: result.summary.candidatesConsidered,
        currentPath: '',
      };
    }
    renderAll();
  }

  async function cancelScan() {
    if (!state.isScanning || state.isStopping) return;
    state.isStopping = true;
    renderHeader();
    if ($('panelBody').dataset.mode === 'scanning') updateScanText();
    try { await api.scanCancel(); } catch { /* ignore */ }
  }

  function toggleItem(id) {
    if (state.isDeleting) return;
    if (state.selected.has(id)) state.selected.delete(id);
    else state.selected.add(id);
    renderStats();
    renderPanel();
  }

  function toggleAllVisible() {
    if (state.isDeleting) return;
    const visible = filteredItems();
    if (allVisibleSelected()) for (const item of visible) state.selected.delete(item.id);
    else for (const item of visible) state.selected.add(item.id);
    renderStats();
    renderPanel();
  }

  function clearFilters() {
    state.filter = 'all';
    state.searchText = '';
    $('searchInput').value = '';
    renderFilters();
    renderStats();
    renderPanel();
  }

  function requestErase() {
    if (state.isScanning || state.isDeleting) return;
    const chosen = selectedVisible();
    if (chosen.length === 0) return;
    state.modal = { type: 'confirm', count: chosen.length, bytes: sumBytes(chosen) };
    renderModal();
  }

  async function confirmErase() {
    if (state.isScanning || state.isDeleting) return;
    const chosen = selectedVisible();
    if (chosen.length === 0) { state.modal = null; renderModal(); return; }
    const ids = chosen.map((i) => i.id);
    const bytes = sumBytes(chosen);
    state.modal = null;
    state.isDeleting = true;
    state.deletingCount = chosen.length;
    state.deletingBytes = bytes;
    renderOverlay();
    renderPanel();
    renderModal();
    try {
      const report = await api.erase(ids);
      finishErase(report, ids);
    } catch (error) {
      state.isDeleting = false;
      state.modal = { type: 'failures', succeededCount: 0, failures: [{ path: '', reason: String((error && error.message) || error) }] };
      renderAll();
    }
  }

  function finishErase(report, requested) {
    state.isDeleting = false;
    const succeeded = new Set((report.succeeded || []).map((s) => s.id));
    state.items = state.items.filter((i) => !succeeded.has(i.id));
    for (const id of requested) state.selected.delete(id);
    for (const failure of report.failed || []) state.failed.set(failure.id, failure.reason);
    state.lastFreedBytes += report.freedBytes || 0;
    const failedCount = (report.failed || []).length;
    const okCount = (report.succeeded || []).length;
    if (failedCount === 0) {
      showToast(okCount === 1 ? `Freed ${fmtBytes(report.freedBytes)}` : `Freed ${fmtBytes(report.freedBytes)} · ${okCount} caches erased`, 'success');
    } else if (okCount === 0) {
      state.modal = { type: 'failures', succeededCount: 0, failures: report.failed };
    } else {
      showToast(`Freed ${fmtBytes(report.freedBytes)}. Some caches were not erased.`, 'info');
      state.modal = { type: 'failures', succeededCount: okCount, failures: report.failed };
    }
    renderAll();
  }

  function showToast(text) {
    state.toast = { text };
    clearTimeout(toastTimer);
    renderToast();
    toastTimer = setTimeout(() => { state.toast = null; renderToast(); }, 3200);
  }

  // ---------- events ----------

  function bindEvents() {
    $('scanBtn').addEventListener('click', () => { if (state.isScanning) cancelScan(); else startScan(); });

    $('eraseBtn').addEventListener('click', () => requestErase());

    $('filters').addEventListener('click', (event) => {
      const btn = event.target.closest('[data-filter]');
      if (!btn) return;
      state.filter = btn.dataset.filter;
      renderFilters();
      renderStats();
      renderPanel();
    });

    const input = $('searchInput');
    input.addEventListener('input', () => {
      state.searchText = input.value;
      renderStats();
      renderPanel();
    });
    $('searchClear').addEventListener('click', () => {
      state.searchText = '';
      input.value = '';
      input.focus();
      renderStats();
      renderPanel();
    });

    $('panelBody').addEventListener('click', (event) => {
      const actionEl = event.target.closest('[data-action]');
      if (!actionEl) return;
      const action = actionEl.dataset.action;
      if (action === 'toggle') toggleItem(actionEl.dataset.id);
      else if (action === 'select-all') toggleAllVisible();
      else if (action === 'clear-filters') clearFilters();
      else if (action === 'empty-scan') startScan();
    });

    $('modal').addEventListener('click', (event) => {
      const btn = event.target.closest('[data-modal-action]');
      if (!btn) return;
      const action = btn.dataset.modalAction;
      if (action === 'confirm') confirmErase();
      else { state.modal = null; renderModal(); }
    });

    const recycleBtn = $('openRecycleBtn');
    if (recycleBtn && api.openRecycleBin) recycleBtn.addEventListener('click', () => api.openRecycleBin());

    document.addEventListener('keydown', (event) => {
      if (event.key === 'Escape') {
        if (state.modal) { state.modal = null; renderModal(); }
      }
    });

    if (api.onProgress) {
      api.onProgress((p) => {
        if (!state.isScanning) return;
        state.progress = p;
        renderStats();
        if ($('panelBody').dataset.mode === 'scanning') updateScanText();
      });
    }
  }

  let inited = false;
  async function init() {
    if (inited) return;
    inited = true;
    if (api && api.appInfo) {
      try {
        const info = await api.appInfo();
        if (info && info.drives && info.drives.length) {
          $('scopeLabel').textContent = (info.drives.length > 1 ? 'ALL FIXED DRIVES' : 'STARTUP DISK') + ' · CACHES OVER 20 MB';
        }
      } catch { /* ignore */ }
    }
    bindEvents();
    renderAll();
    if (!isSnapshot && params.get('noautoscan') !== '1') startScan();
    window.__cacheCleanerReady = true;
  }

  // Development-only hook used by the off-screen snapshot tool.
  window.__applySnapshot = (snap) => {
    if (snap.homePath) homePath = snap.homePath;
    state.items = snap.items || [];
    state.selected = new Set(snap.selectedIDs || []);
    state.isScanning = !!snap.isScanning;
    state.isStopping = !!snap.isStopping;
    state.isDeleting = !!snap.isDeleting;
    state.progress = snap.progress || state.progress;
    state.summary = snap.summary || null;
    state.hasCompletedScan = !!snap.hasCompletedScan;
    state.lastAttemptWasCancelled = !!snap.lastAttemptWasCancelled;
    state.filter = snap.filter || 'all';
    state.searchText = snap.searchText || '';
    $('searchInput').value = state.searchText;
    state.failed = new Map(Object.entries(snap.failed || {}));
    state.lastFreedBytes = snap.lastFreedBytes || 0;
    state.deletingCount = snap.deletingCount || 0;
    state.deletingBytes = snap.deletingBytes || 0;
    state.modal = snap.modal || null;
    state.toast = snap.toast || null;
    $('panelBody').dataset.mode = '';
    renderAll();
  };

  window.__cacheCleaner = { state };

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();
})();
