param(
  [string]$Dir = "D:\NaiWaTank",
  [string]$ShortcutName = "奶蛙水族箱",
  [string]$Repo = "zaizai095/naiwa-aquarium",
  [string]$Base = "http://202.189.50.254",
  [ValidateSet("auto", "github", "server")]
  [string]$Source = "auto"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Say($msg) { Write-Host $msg }

Say ""
Say "  奶蛙水族箱 · 一键安装"
Say "  ----------------------------------------"
Say "  正在查询最新版本…"

# 1. 取版本信息：GitHub Releases 优先，取不到就用官方服务器
$cands = @()

if ($Source -ne "server") {
  try {
    $rel = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -Headers @{ "User-Agent" = "naiwa-installer" } -TimeoutSec 20
    $asset = $rel.assets | Where-Object { $_.name -like "*.zip" } | Select-Object -First 1
    if ($asset) {
      $cands += @{ Url = $asset.browser_download_url; Ver = ($rel.tag_name -replace "^v", ""); SizeMB = [math]::Round($asset.size / 1MB, 1); From = "GitHub" }
    }
  } catch { }
}

if ($Source -ne "github") {
  try {
    $info = Invoke-RestMethod -Uri "$Base/api/download-info" -TimeoutSec 15 -UseBasicParsing
    if ($info.pkg) {
      $cands += @{ Url = "$Base" + $info.pkg; Ver = $info.version; SizeMB = [math]::Round($info.size / 1MB, 1); From = "官方服务器" }
    }
  } catch { }
}

if ($cands.Count -eq 0) {
  Say "  [x] 获取下载地址失败，请检查网络后重试。"
  exit 1
}

$pick = $cands[0]
Say ("  最新版本：v{0}（{1} MB，来源 {2}）" -f $pick.Ver, $pick.SizeMB, $pick.From)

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

# 3. 下载（卡住 20 秒不动就换下一个源）
$zip = Join-Path $env:TEMP ("naiwa-" + [guid]::NewGuid().ToString("N").Substring(0, 8) + ".zip")

function Download-File($url, $out) {
  $wc = New-Object System.Net.WebClient
  $wc.Headers.Add("User-Agent", "naiwa-installer")
  $task = $wc.DownloadFileTaskAsync([Uri]$url, $out)
  $last = -1
  $lastChange = Get-Date
  while (-not $task.IsCompleted) {
    Start-Sleep -Milliseconds 500
    $cur = 0
    if (Test-Path $out) { try { $cur = (Get-Item $out).Length } catch {} }
    if ($cur -ne $last) { $last = $cur; $lastChange = Get-Date }
    elseif (((Get-Date) - $lastChange).TotalSeconds -gt 20) {
      try { $wc.CancelAsync() } catch {}
      Start-Sleep -Milliseconds 600
      throw "下载卡住了"
    }
  }
  if ($task.IsFaulted) { throw $task.Exception.InnerException.Message }
  if (-not (Test-Path $out) -or (Get-Item $out).Length -lt 1MB) { throw "文件不完整" }
}

$ok = $false
foreach ($c in $cands) {
  try {
    Say ("  正在从 {0} 下载…（{1} MB，请稍等）" -f $c.From, $c.SizeMB)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Download-File $c.Url $zip
    $sw.Stop()
    $gotMB = [math]::Round((Get-Item $zip).Length / 1MB, 1)
    Say ("  下载完成：{0} MB，用时 {1} 秒" -f $gotMB, [math]::Round($sw.Elapsed.TotalSeconds, 0))
    $pick = $c
    $ok = $true
    break
  } catch {
    Say ("  [!] 这个源没成功（{0}），换下一个…" -f $_.Exception.Message)
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
  }
}

if (-not $ok) {
  Say "  [x] 所有下载源都失败了，请稍后再试或联系作者。"
  exit 1
}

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