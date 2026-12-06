/* 奶蛙水族箱 · 版本检查与强制更新（跳转下载页模式） */
const { app, BrowserWindow, ipcMain, shell } = require('electron');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const DEFAULT_BASE = 'http://127.0.0.1:8787';
const CHECK_INTERVAL = 20 * 60 * 1000;   // 运行中每 20 分钟查一次

let updaterWin = null;
let info = null;
let opening = false;
let mainWin = null;
let locked = false;

/* ---------- 更新期间锁住主窗口：不许玩 ---------- */
function lockMain(force) {
  locked = true;
  if (!mainWin || mainWin.isDestroyed()) return;
  if (force) {
    mainWin.hide();              // 强制更新：直接收起鱼缸
  } else {
    mainWin.setEnabled(false);   // 可选更新：窗口还在但点不动
  }
}
function unlockMain() {
  locked = false;
  if (!mainWin || mainWin.isDestroyed()) return;
  mainWin.setEnabled(true);
  mainWin.show();
}
function isLocked() { return locked; }

/* ---------- 配置 ---------- */
function cfgPath() { return path.join(app.getPath('userData'), 'update.json'); }

function serverBase() {
  try {
    const j = JSON.parse(fs.readFileSync(cfgPath(), 'utf8'));
    if (j && j.base) return String(j.base).replace(/\/+$/, '');
  } catch (e) {}
  // 安装目录下的 update-base.txt：换服务器时改这一个文件即可，不用重新打包
  try {
    const t = fs.readFileSync(path.join(path.dirname(process.execPath), 'update-base.txt'), 'utf8').trim();
    if (t) return t.replace(/\/+$/, '');
  } catch (e) {}
  return (process.env.NAIWA_UPDATE_BASE || DEFAULT_BASE).replace(/\/+$/, '');
}

function ensureCfg() {
  try {
    fs.mkdirSync(path.dirname(cfgPath()), { recursive: true });
    if (!fs.existsSync(cfgPath())) {
      fs.writeFileSync(cfgPath(), JSON.stringify({ base: serverBase() }, null, 2), 'utf8');
    }
  } catch (e) {}
}

function machineId() {
  const p = path.join(app.getPath('userData'), 'install-id.txt');
  try { return fs.readFileSync(p, 'utf8').trim(); } catch (e) {}
  const v = crypto.randomBytes(8).toString('hex');
  try { fs.writeFileSync(p, v, 'utf8'); } catch (e) {}
  return v;
}

/* ---------- 版本比较 ---------- */
function parts(v) {
  return String(v || '0').split(/[.\-+]/).map((x) => parseInt(x, 10) || 0).slice(0, 4);
}
function isNewer(a, b) {
  const x = parts(a), y = parts(b);
  for (let i = 0; i < 4; i++) {
    if ((x[i] || 0) > (y[i] || 0)) return true;
    if ((x[i] || 0) < (y[i] || 0)) return false;
  }
  return false;
}

/* ---------- 检查 ---------- */
async function check(silent) {
  const base = serverBase();
  try {
    const url = `${base}/api/latest?version=${encodeURIComponent(app.getVersion())}&id=${machineId()}`;
    const res = await fetch(url, { cache: 'no-store' });
    if (!res.ok) return;
    const j = await res.json();
    if (!j || !j.version || !isNewer(j.version, app.getVersion())) return;
    if (!j.url) return;
    openWindow(j);
  } catch (e) {
    if (!silent) console.log('[update] check failed:', e.message);
  }
}

/* ---------- 弹窗 ---------- */
function openWindow(j) {
  info = j;
  if (updaterWin && !updaterWin.isDestroyed()) { updaterWin.focus(); return; }
  updaterWin = new BrowserWindow({
    width: 440, height: 330, frame: false, resizable: false, maximizable: false,
    fullscreenable: false, alwaysOnTop: true, center: true, show: false,
    backgroundColor: '#08222c', title: '奶蛙水族箱 · 更新',
    webPreferences: {
      preload: path.join(__dirname, 'preload-update.js'),
      contextIsolation: true, nodeIntegration: false
    }
  });
  updaterWin.setAlwaysOnTop(true, 'screen-saver');
  updaterWin.loadFile(path.join(__dirname, 'update.html'), {
    query: {
      v: j.version,
      notes: (j.notes || '').slice(0, 500),
      force: j.force ? '1' : '0'
    }
  });
  updaterWin.once('ready-to-show', () => updaterWin.show());
  lockMain(!!j.force);
  updaterWin.on('close', (e) => {
    if (j.force) e.preventDefault();   // 强制更新：窗口不许关
    else if (updaterWin) updaterWin = null;
  });
  updaterWin.on('closed', () => {
    updaterWin = null;
    if (!j.force) unlockMain();
  });
}

function sendUI(ch, data) {
  if (updaterWin && !updaterWin.isDestroyed()) updaterWin.webContents.send(ch, data);
}

/* ---------- 点「前往下载」：打开浏览器下载页，然后退出程序以便覆盖安装 ---------- */
async function goDownload() {
  if (!info || !info.url || opening) return;
  opening = true;
  const base = serverBase();
  const target = /^https?:\/\//i.test(info.url)
    ? info.url
    : (/^www\./i.test(info.url) ? 'https://' + info.url : base + (info.url.startsWith('/') ? '' : '/') + info.url);
  try {
    await shell.openExternal(target);
    sendUI('update:status', { status: 'opened', message: '已在浏览器打开下载页' });
  } catch (e) {
    opening = false;
    sendUI('update:status', { status: 'error', message: '打不开下载页：' + e.message });
    return;
  }
  // 3.5 秒后退出：这样下载的安装包可以直接覆盖旧文件
  setTimeout(() => app.exit(0), 3500);
}

/* ---------- IPC ---------- */
ipcMain.on('update:start', () => goDownload());
ipcMain.on('update:later', () => {
  if (info && !info.force && updaterWin && !updaterWin.isDestroyed()) updaterWin.destroy();
});

/* ---------- 埋点：打开次数 / 心跳 ---------- */
function track(evt) {
  try {
    const scr = require('electron').screen.getPrimaryDisplay().size;
    fetch(`${serverBase()}/api/evt`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        id: machineId(),
        evt,
        version: app.getVersion(),
        os: `${process.platform} ${require('os').release()}`,
        screen: `${scr.width}x${scr.height}`
      })
    }).catch(() => {});
  } catch (e) {}
}

function startUpdater(win) {
  if (win) mainWin = win;
  ensureCfg();
  setTimeout(() => check(true), 2500);
  setInterval(() => check(true), CHECK_INTERVAL);
  track('open');
  setInterval(() => track('hb'), 5 * 60 * 1000);
}

module.exports = { startUpdater, check, isLocked };