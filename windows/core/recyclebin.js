'use strict';

// Windows keeps deleted items in "<drive>\\$Recycle.Bin\\<user SID>".
// Each deleted item has two files:
//   $I<id>  - a small record with the original path, size and deletion time
//   $R<id>  - the actual deleted file or folder
// The original name is inside the $I record, so cache-named trashed items can be found safely.

const fs = require('fs');
const path = require('path');

const MAX_RECORD_BYTES = 64 * 1024;

function readRecord(infoPath) {
  const stat = fs.lstatSync(infoPath);
  if (!stat.isFile() || stat.isSymbolicLink()) return null;
  if (stat.size < 16 || stat.size > MAX_RECORD_BYTES) return null;
  const buf = fs.readFileSync(infoPath);
  if (buf.length < 16) return null;

  const version = Number(buf.readBigUInt64LE(0));
  const sizeBig = buf.readBigUInt64LE(8);
  const size = sizeBig > BigInt(Number.MAX_SAFE_INTEGER) ? Number.MAX_SAFE_INTEGER : Number(sizeBig);
  let originalPath = null;

  if (version >= 2) {
    if (buf.length < 28) return null;
    // Offset 24: length of the original path in characters (including the null terminator).
    // The path is UTF-16LE and null terminated. Decode to the first null to be safe.
    let text = buf.subarray(28).toString('utf16le');
    const end = text.indexOf('\u0000');
    if (end >= 0) text = text.slice(0, end);
    originalPath = text.trim();
  } else {
    // Very old Windows versions stored a fixed 260-character path at offset 24.
    if (buf.length < 24) return null;
    let text = buf.subarray(24, Math.min(buf.length, 24 + 520)).toString('utf16le');
    const end = text.indexOf('\u0000');
    if (end >= 0) text = text.slice(0, end);
    originalPath = text.trim();
  }

  if (!originalPath || !/^([A-Za-z]:[\\/]|\/)/.test(originalPath)) return null;
  return { version, size, originalPath };
}

function pairPath(infoPath) {
  const dir = path.dirname(infoPath);
  const base = path.basename(infoPath);
  if (!/^\$i/i.test(base)) return null;
  return path.join(dir, '$R' + base.slice(2));
}

// Lists cache-named items in one Recycle Bin folder, using the given rules.
function listRecycleCandidates(rules, binDir) {
  const out = [];
  let names;
  try {
    names = fs.readdirSync(binDir);
  } catch {
    return out;
  }
  for (const name of names) {
    if (!/^\$i/i.test(name)) continue;
    const infoPath = path.join(binDir, name);
    let record;
    try {
      record = readRecord(infoPath);
    } catch {
      continue;
    }
    if (!record) continue;
    const dataPath = pairPath(infoPath);
    if (!dataPath) continue;
    let dataStat;
    try {
      dataStat = fs.lstatSync(dataPath);
    } catch {
      continue;
    }
    if (dataStat.isSymbolicLink()) continue;
    if (!dataStat.isDirectory() && !dataStat.isFile()) continue;
    const originalBase = path.basename(record.originalPath);
    if (!rules.isEligibleTrashOriginal(record.originalPath, originalBase, dataStat.isDirectory)) continue;
    out.push({
      infoPath,
      dataPath,
      originalPath: record.originalPath,
      originalName: originalBase,
      originalParent: path.dirname(record.originalPath),
      isDirectory: dataStat.isDirectory(),
      sizeBytes: record.size,
      binDir,
    });
  }
  return out;
}

module.exports = { readRecord, pairPath, listRecycleCandidates };
