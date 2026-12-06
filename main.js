const { app, BrowserWindow, Tray, Menu, globalShortcut, ipcMain, nativeImage, screen } = require('electron');
const path = require('path');
const fs = require('fs');

let win = null;
let tray = null;
let pinned = true;

const settingsPath = () => path.join(app.getPath('userData'), 'window.json');

function loadBounds() {
  try {
    const b = JSON.parse(fs.readFileSync(settingsPath(), 'utf8'));
    const area = screen.getPrimaryDisplay().workArea;
    if (b && b.width >= 420 && b.width <= 1200 && b.height >= 320 && b.height <= 900 &&
        b.x >= area.x - 50 && b.y >= area.y - 50 &&
        b.x + b.width <= area.x + area.width + 50 && b.y + b.height <= area.y + area.height + 50) {
      return b;
    }
  } catch (e) {}
  return null;
}

function saveBounds() {
  if (!win || win.isDestroyed()) return;
  try {
    fs.mkdirSync(path.dirname(settingsPath()), { recursive: true });
    fs.writeFileSync(settingsPath(), JSON.stringify(win.getBounds()));
  } catch (e) {}
}

function createWindow() {
  const area = screen.getPrimaryDisplay().workArea;
  const saved = loadBounds();
  const width = saved ? saved.width : 720;
  const height = saved ? saved.height : 560;

  win = new BrowserWindow({
    width,
    height,
    x: saved ? saved.x : area.x + area.width - width - 36,
    y: saved ? saved.y : area.y + area.height - height - 36,
    minWidth: 480,
    minHeight: 400,
    transparent: true,
    frame: false,
    resizable: true,
    maximizable: false,
    fullscreenable: false,
    skipTaskbar: true,
    alwaysOnTop: pinned,
    hasShadow: true,
    backgroundColor: '#00000000',
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false,
      backgroundThrottling: false
    }
  });

  win.setAlwaysOnTop(pinned, 'floating');
  win.loadFile(path.join(__dirname, 'index.html'));
  win.on('moved', saveBounds);
  win.on('resized', saveBounds);
  win.on('closed', () => { win = null; });
}

function send(action) {
  if (win && !win.isDestroyed()) win.webContents.send('action', action);
}

function refreshTray() {
  if (!tray) return;
  const visible = !!(win && !win.isDestroyed() && win.isVisible());
  tray.setContextMenu(Menu.buildFromTemplate([
    { label: visible ? '收起鱼缸' : '显示鱼缸', click: toggleVisible },
    { label: '投喂一颗', click: () => send('feed') },
    { label: '逗它一下', click: () => send('laugh') },
    { type: 'separator' },
    {
      label: '总在最前',
      type: 'checkbox',
      checked: pinned,
      click: (item) => {
        pinned = item.checked;
        if (win && !win.isDestroyed()) win.setAlwaysOnTop(pinned, 'floating');
      }
    },
    { type: 'separator' },
    { label: '退出', click: () => app.quit() }
  ]));
  tray.setToolTip('奶蛙水族箱 · Ctrl+Alt+N 显示/收起');
}

function toggleVisible() {
  try { if (updater.isLocked()) return; } catch (e) {}
  if (!win || win.isDestroyed()) { createWindow(); return; }
  if (win.isVisible()) win.hide(); else { win.show(); win.focus(); }
  refreshTray();
}

app.whenReady().then(() => {
  if (process.platform === 'win32') app.setAppUserModelId('com.naiwa.aquarium');
  createWindow();
  tray = new Tray(nativeImage.createFromPath(path.join(__dirname, 'tray.png')));
  tray.on('click', toggleVisible);
  refreshTray();
  globalShortcut.register('CommandOrControl+Alt+N', toggleVisible);
  win.on('show', refreshTray);
  win.on('hide', refreshTray);
  try { require('./updater').startUpdater(win); } catch (e) { console.log('updater failed', e.message); }
});

ipcMain.handle('app:version', () => app.getVersion());
ipcMain.on('hide', () => { if (win) win.hide(); refreshTray(); });
ipcMain.on('quit', () => app.quit());

app.on('will-quit', () => globalShortcut.unregisterAll());
app.on('window-all-closed', () => app.quit());