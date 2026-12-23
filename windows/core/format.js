'use strict';

function formatBytes(n) {
  if (!Number.isFinite(n) || n < 0) n = 0;
  if (n < 1000) return `${Math.round(n)} bytes`;
  const units = ['KB', 'MB', 'GB', 'TB'];
  let value = n / 1000;
  let unit = 0;
  while (value >= 1000 && unit < units.length - 1) {
    value /= 1000;
    unit++;
  }
  let digits;
  if (value >= 100) digits = 0;
  else if (value >= 10) digits = 1;
  else digits = 2;
  return `${value.toFixed(digits)} ${units[unit]}`;
}

function formatCount(n) {
  return Number(n || 0).toLocaleString('en-US');
}

function formatDuration(seconds) {
  const s = Math.max(0, Number(seconds) || 0);
  if (s < 60) return `${s.toFixed(1)} s`;
  const m = Math.floor(s / 60);
  const rest = Math.round(s % 60);
  return `${m} min ${rest} s`;
}

function abbreviatePath(p, homePath) {
  if (!p) return '';
  const sep = p.includes('\\') ? '\\' : '/';
  const home = (homePath || '').replace(/[\\/]+$/, '');
  if (home && (p === home || p.startsWith(home + sep))) {
    const rest = p.slice(home.length);
    return '~' + (rest || sep);
  }
  return p;
}

module.exports = { formatBytes, formatCount, formatDuration, abbreviatePath };
