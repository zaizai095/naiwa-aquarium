const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('upd', {
  start: () => ipcRenderer.send('update:start'),
  later: () => ipcRenderer.send('update:later'),
  onStatus: (cb) => ipcRenderer.on('update:status', (_e, s) => cb(s))
});