'use strict';

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('cacheCleaner', {
  scanStart: () => ipcRenderer.invoke('scan:start'),
  scanCancel: () => ipcRenderer.invoke('scan:cancel'),
  erase: (ids) => ipcRenderer.invoke('erase', ids),
  appInfo: () => ipcRenderer.invoke('app:info'),
  showItem: (p) => ipcRenderer.invoke('shell:show-item', p),
  openRecycleBin: () => ipcRenderer.invoke('shell:open-recycle-bin'),
  onProgress: (callback) => {
    const listener = (_event, progress) => callback(progress);
    ipcRenderer.on('scan:progress', listener);
    return () => ipcRenderer.removeListener('scan:progress', listener);
  },
});
