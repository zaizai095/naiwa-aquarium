param(
  [string]$Dir = "D:\NaiWaTank",
  [string]$ShortcutName = "奶蛙水族箱",
  [string]$Repo = "zaizai095/naiwa-aquarium",
  [string]$Base = "http://202.189.50.254"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

function Say($msg) { Write-Host $msg }

Say ""
Say "  奶蛙水族箱 · 一键安装（GitHub 版）"
Say "  ----------------------------------------"

# 1. 找安装包：先 GitHub Releases，失败再回退到官方服务器
$zipUrl = $null
$ver = ""
$sizeMB = 0
Say "  正在查询最新版本…"
try {
  $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers @{ "User-Agent" = "naiwa-installer" } -TimeoutSec 25
  $asset = $rel.assets | Where-Object { $_.name -like "*.zip" } | Select-Object -First 1
  if ($asset) {
    $zipUrl = $asset.browser_download_url
    $ver = $rel.tag_name -replace "^v", ""
    $sizeMB = [math]::Round($asset.size / 1MB, 1)
  }
} catch { }

if (-not $zipUrl) {
  try {
    $info = Invoke-RestMethod -Uri "$Base/api/download-info" -TimeoutSec 20 -UseBasicParsing
    if ($info.pkg) {
      $zipUrl = "$Base" + $info.pkg
      $ver = $info.version
      $sizeMB = [math]::Round($info.size / 1MB, 1)
    }
  } catch {
    Say ("  [x] 下载地址获取失败：" + $_.Exception.Message)
    Say "      请检查网络后重试。"
    exit 1
  }
}

if (-not $zipUrl) {
  Say "  [x] 没有找到可用的安装包（GitHub Releases 和官方服务器都没取到）"
  exit 1
}

Say "  最新版本：v$ver（$sizeMB MB）"
Say "  下载地址：$zipUrl"

# 2. 关掉正在运行的旧版本，避免文件占用
$running = Get-Process -Name "奶蛙水族箱" -ErrorAction SilentlyContinue
if ($running) {
  Say "  关闭正在运行的旧版本…"
  foreach ($p in $running) {
    try { $p.CloseMainWindow() | Out-Null } catch {}
    Start-Sleep -Milliseconds 800
    if (-not $p.HasExited) { try { $p.Kill() } catch {} }
  }
  Start-Sleep -Milliseconds 500
}

# 3. 下载
$zip = Join-Path $env:TEMP ("naiwa-" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".zip")
Say "  正在下载…（$sizeMB MB，稍等一会儿）"
$sw = [System.Diagnostics.Stopwatch]::StartNew()
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$wc = New-Object System.Net.WebClient
$wc.Headers.Add("User-Agent", "naiwa-installer")
$wc.DownloadFile($zipUrl, $zip)
$sw.Stop()
$gotMB = [math]::Round((Get-Item $zip).Length / 1MB, 1)
Say ("  下载完成：{0} MB，用时 {1} 秒" -f $gotMB, [math]::Round($sw.Elapsed.TotalSeconds, 0))

# 4. 解压到目标目录
if (-not (Test-Path $Dir)) { New-Item -ItemType Directory -Path $Dir -Force | Out-Null }
Say "  正在解压到 $Dir …"
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $Dir, [System.Text.Encoding]::UTF8)
Remove-Item $zip -Force -ErrorAction SilentlyContinue

# 4.5 固定更新服务器，保证以后能收到更新弹窗
try {
  [System.IO.File]::WriteAllText((Join-Path $Dir "update-base.txt"), $Base, (New-Object System.Text.UTF8Encoding($false)))
} catch {}

$exe = Join-Path $Dir "奶蛙水族箱.exe"
if (-not (Test-Path $exe)) {
  $found = Get-ChildItem -Path $Dir -Filter "奶蛙水族箱.exe" -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($found) { $exe = $found.FullName } else { Say "  [x] 解压后没找到 奶蛙水族箱.exe"; exit 1 }
}

# 5. 桌面快捷方式
$desktop = [Environment]::GetFolderPath("Desktop")
$lnk = Join-Path $desktop "$ShortcutName.lnk"
$ws = New-Object -ComObject WScript.Shell
$sc = $ws.CreateShortcut($lnk)
$sc.TargetPath = $exe
$sc.WorkingDirectory = Split-Path $exe
$sc.IconLocation = $exe + ",0"
$sc.Description = "奶蛙水族箱"
$sc.Save()
Say "  桌面快捷方式：$lnk"

# 6. 启动
Say "  正在启动…"
Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe)

Say ""
Say "  安装完成！双击桌面的「$ShortcutName」即可打开。"
Say "  有新版本时程序会自动弹窗提示。"
Say ""