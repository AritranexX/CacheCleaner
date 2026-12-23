'use strict';

const fs = require('fs');

// Permanently removes selected caches. Items never go to the Recycle Bin.
// Every item is checked again right before removal so a stale or changed selection cannot
// remove anything else.
function deleteItems(rules, items) {
  const succeeded = [];
  const failed = [];
  let freedBytes = 0;

  for (const item of items) {
    const refusal = rules.deletionRefusal(item);
    if (refusal) {
      failed.push({ id: item.id, path: item.path, reason: refusal });
      continue;
    }
    try {
      if (item.kind === 'recycle') {
        // Delete the trashed data first, then its record. If the data cannot be removed,
        // the record stays so the item is still visible in the Recycle Bin.
        removePath(item.recycle.dataPath, item.isDirectory);
        removePath(item.recycle.infoPath, false);
      } else {
        removePath(item.path, item.isDirectory);
      }
      succeeded.push({ id: item.id, path: item.path });
      freedBytes += item.sizeBytes;
    } catch (error) {
      failed.push({ id: item.id, path: item.path, reason: friendlyMessage(error) });
    }
  }

  return { succeeded, failed, freedBytes };
}

function removePath(p, isDirectory) {
  if (isDirectory) {
    fs.rmSync(p, { recursive: true, force: false, maxRetries: 2 });
  } else {
    fs.unlinkSync(p);
  }
}

function friendlyMessage(error) {
  const code = error && error.code;
  switch (code) {
    case 'EACCES':
    case 'EPERM':
      return 'Permission denied.';
    case 'ENOENT':
      return 'It was already removed.';
    case 'EBUSY':
      return 'It is in use by another app.';
    case 'ENOTEMPTY':
      return 'Some files inside could not be removed.';
    default:
      return (error && error.message) ? String(error.message).replace(/^.*?: /, '') : 'Could not erase.';
  }
}

module.exports = { deleteItems };
