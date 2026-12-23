'use strict';

// Small path helpers that work with Windows paths on any host (tests run on macOS too).
// All rule paths use backslashes on Windows and forward slashes elsewhere, chosen by `pathLib`.

const path = require('path');

function makePathTools(win) {
  const lib = win ? path.win32 : path.posix;

  function normalize(p) {
    // Resolve `.` and `..` and unify separators, but do not touch the filesystem.
    let out = lib.normalize(p);
    if (win && /^[a-z]:\\/i.test(out) === false && /^[a-z]:/i.test(out)) {
      out = out[0] + ':\\' + out.slice(3);
    }
    return out;
  }

  function join(...parts) {
    return lib.join(...parts);
  }

  function dirname(p) {
    return lib.dirname(p);
  }

  function basename(p) {
    return lib.basename(p);
  }

  function lower(p) {
    return String(p).toLowerCase();
  }

  function isAtOrBelow(p, prefix) {
    const a = lower(p);
    const b = lower(prefix);
    return a === b || a.startsWith(b + lib.sep);
  }

  return { lib, normalize, join, dirname, basename, lower, isAtOrBelow };
}

module.exports = { makePathTools };
