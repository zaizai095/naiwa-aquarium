const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('aquarium', {
  onAction: (cb) => ipcRenderer.on('action', (_e, action) => cb(action)),
  hide: () => ipcRenderer.send('hide'),
  quit: () => ipcRenderer.send('quit'),
  version: () => ipcRenderer.invoke('app:version')
});