# hog-hunter.ps1 —— 扒出夜里偷电的那几个，还有杀不掉的
#
# 用法：
#   .\hog-hunter.ps1                 抓一份完整快照：息屏耗电 + 唤醒锁 + CPU + 白名单 + 常驻
#   .\hog-hunter.ps1 -Sample 60      额外采样 60 秒 CPU（每 5 秒一次，取平均），这会儿最好锁屏
#   .\hog-hunter.ps1 -Kill           对榜单里的第三方做「杀不死」测试（会真的 force-stop，逐个确认）
#
# 「杀不掉」的四种成因，脚本都会标：
#   常驻   persistent=true，system_server 会立刻拉回来
#   白名单 在 deviceidle 白名单上，省电策略不管它
#   前台服务 挂着常驻通知，杀了也会被自己的服务拉活
#   唤醒锁 拿着 partial wake lock，CPU 睡不下去
#
# 数据来自 dumpsys batterystats（息屏段 + 唤醒锁累计）、dumpsys cpuinfo、deviceidle whitelist。

param(
  [int]$Sample = 0,
  [switch]$Kill
)

$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ADB = @(
  (Get-Command adb -ErrorAction SilentlyContinue).Source,
  "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe",
  "$env:ProgramFiles\platform-tools\adb.exe",
  "C:\platform-tools\adb.exe",
  (Join-Path $PSScriptRoot 'platform-tools\adb.exe')
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $ADB) {
  Write-Host '[!] 没找到 adb。装个 platform-tools，把目录加进 PATH，或放到 C:\platform-tools。'
  exit 1
}

function Sh($cmd) { return ((& $ADB shell $cmd 2>$null) -join "`n") }

Write-Host '========== 息屏耗电猎手 ==========' -ForegroundColor Cyan
& $ADB get-state 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Host '[i] 没设备，重试一次…'
  & $ADB kill-server 2>$null | Out-Null
  Start-Sleep -Milliseconds 700
  & $ADB get-state 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-Host '[!] 还是连不上。'; Read-Host '回车退出' | Out-Null; exit 1 }
}

$model = (Sh 'getprop ro.product.model').Trim()
$osname = (Sh 'getprop ro.mi.os.version.name').Trim()
$osver = (Sh 'getprop ro.build.version.release').Trim()
Write-Host "[i] 设备: $model / Android $osver $osname"

# ---------- 包名 <-> uid <-> 中文名 ----------
$pkgByUid = @{}; $uidByPkg = @{}
foreach ($l in ((Sh 'pm list packages -U') -split "`n")) {
  if ($l -match '^package:(\S+) uid:(\d+)') {
    $pkgByUid[[int]$Matches[2]] = $Matches[1]
    $uidByPkg[$Matches[1]] = [int]$Matches[2]
  }
}
$label = @{}
$cacheFile = Join-Path $PSScriptRoot 'app-names.json'
if (Test-Path $cacheFile) {
  try {
    $o = Get-Content $cacheFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($p in $o.PSObject.Properties) { $label[$p.Name] = [string]$p.Value }
  } catch { }
}
function NameOf($pkg) { if ($label.ContainsKey($pkg)) { return $label[$pkg] } return $pkg }

# ---------- batterystats：息屏耗电 + 唤醒锁累计 ----------
$t0 = Get-Date
Write-Host '[i] 拉 batterystats，算息屏段和唤醒锁…'
$bsFile = Join-Path $env:TEMP ('hog_' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
& $ADB shell 'dumpsys batterystats --charged' > $bsFile 2>$null

$off = @{}; $cur = $null
$wl = @{}; $inWl = $false
foreach ($l in (Get-Content $bsFile -Encoding utf8)) {
  if ($l -match 'All partial wake locks:') { $inWl = $true; continue }
  if ($inWl) {
    if ($l -match '^\s*Wake lock (\S+) (.+?):\s+(.+?)\s*\((\d+) times\)') {
      $owner = $Matches[1]; $tag = $Matches[2].Trim(); $dur = $Matches[3]; $times = [int]$Matches[4]
      $sec = 0.0
      if ($l -match 'actual=(\d+)') { $sec = [double]$Matches[1] / 1000 }
      else {
        if ($dur -match '(\d+)h') { $sec += [int]$Matches[1] * 3600 }
        if ($dur -match '(\d+)m') { $sec += [int]$Matches[1] * 60 }
        if ($dur -match '(\d+)s') { $sec += [int]$Matches[1] }
      }
      if (-not $wl.ContainsKey($owner)) { $wl[$owner] = @{ sec = 0.0; tags = @() } }
      $wl[$owner].sec += $sec
      $wl[$owner].tags += ("{0}({1}次)" -f $tag, $times)
    } elseif ($l -match '^\s*$' -or ($l -match '^\S' -and $l -notmatch 'Wake lock')) {
      $inWl = $false
    }
    continue
  }
  if ($l -match '^\s+UID\s+(\S+):\s+([\d.]+)') {
    $raw = $Matches[1]
    if ($raw -match '^u0a(\d+)$') { $cur = 10000 + [int]$Matches[1] }
    elseif ($raw -match '^\d+$') { $cur = [int]$raw }
    else { $cur = $null }
    continue
  }
  if ($cur -ne $null -and -not $off.ContainsKey($cur) -and $l -match '^\s+\(on battery, screen off[^)]*\)(.*)$') {
    $rest = $Matches[1]; $s = 0.0
    if ($rest -match 'cpu=([\d.]+)') { $s += [double]$Matches[1] }
    if ($rest -match 'wakelock=([\d.]+)') { $s += [double]$Matches[1] }
    if ($rest -match 'mobile_radio=([\d.]+)') { $s += [double]$Matches[1] }
    if ($rest -match 'audio=([\d.]+)') { $s += [double]$Matches[1] }
    $off[$cur] = $s
  }
}
Remove-Item $bsFile -Force -ErrorAction SilentlyContinue
Write-Host ("[i] 解析完，用时 {0:N1} 秒" -f ((Get-Date) - $t0).TotalSeconds) -ForegroundColor DarkGray

# ---------- CPU ----------
function Get-CpuRows {
  $rows = @{}
  foreach ($l in ((Sh 'dumpsys cpuinfo') -split "`n")) {
    if ($l -match '^\s*([\d.]+)%\s+(\d+)/([^:]+):') {
      $pct = [double]$Matches[1]; $name = $Matches[3].Trim()
      if ($rows.ContainsKey($name)) { $rows[$name] += $pct } else { $rows[$name] = $pct }
    }
  }
  return $rows
}
$cpu = $null
if ($Sample -gt 0) {
  Write-Host "[i] 采样 $Sample 秒…（这会儿把屏幕关了）"
  $acc = @{}; $n = 0
  $end = (Get-Date).AddSeconds($Sample)
  while ((Get-Date) -lt $end) {
    $snap = Get-CpuRows
    foreach ($k in $snap.Keys) { if ($acc.ContainsKey($k)) { $acc[$k] += $snap[$k] } else { $acc[$k] = $snap[$k] } }
    $n++; Start-Sleep -Seconds 5
  }
  if ($n -gt 0) { $cpu = @{}; foreach ($k in $acc.Keys) { $cpu[$k] = $acc[$k] / $n } }
} else { $cpu = Get-CpuRows }

# ---------- 白名单 ----------
$white = @{}
foreach ($l in ((Sh 'dumpsys deviceidle whitelist') -split "`n")) {
  if ($l -match '^(\w[\w-]*),([\w.]+),(\d+)') { if (-not $white.ContainsKey($Matches[2])) { $white[$Matches[2]] = $Matches[1] } }
}

# ---------- 前台服务 ----------
$fgSvc = @{}
foreach ($l in ((Sh 'dumpsys activity services') -split "`n")) {
  if ($l -match 'ServiceRecord\{[^ ]+ u0 ([\w.]+)/') {
    if ($l -match 'isForeground=true') { $fgSvc[$Matches[1]] = 1 }
  }
}

# ---------- 常驻 ----------
$persistent = @{}
$procName = $null
foreach ($l in ((Sh 'dumpsys activity processes') -split "`n")) {
  if ($l -match 'ProcessRecord\{[0-9a-f]+ (\d+):([^/]+)/') { $procName = $Matches[2] }
  elseif ($l -match 'persistent=true' -and $procName) {
    if ($procName -match '^([a-zA-Z][\w.]+?)(:|$)') { $persistent[$Matches[1]] = 1 }
  }
}

# ---------- 汇总 ----------
$rows = @()
$seen = @{}
foreach ($u in $off.Keys) {
  $pkg = $pkgByUid[$u]
  if (-not $pkg) { continue }
  $seen[$pkg] = 1
  $rows += [pscustomobject]@{ Pkg = $pkg; Off = [math]::Round($off[$u], 1); Cpu = 0.0 }
}
foreach ($name in $cpu.Keys) {
  $pkg = ''
  if ($name -match '^([a-zA-Z][\w.]+?)(:|$)') { $pkg = $Matches[1] }
  if (-not $uidByPkg.ContainsKey($pkg)) { continue }
  if ($seen.ContainsKey($pkg)) {
    $r = $rows | Where-Object { $_.Pkg -eq $pkg } | Select-Object -First 1
    $r.Cpu = [math]::Round([double]$cpu[$name], 2)
  } else {
    $seen[$pkg] = 1
    $rows += [pscustomobject]@{ Pkg = $pkg; Off = 0.0; Cpu = [math]::Round([double]$cpu[$name], 2) }
  }
}

foreach ($r in $rows) {
  $u = $uidByPkg[$r.Pkg]
  $flags = @()
  if ($persistent.ContainsKey($r.Pkg)) { $flags += '常驻' }
  if ($white.ContainsKey($r.Pkg)) { $flags += '白名单' }
  if ($fgSvc.ContainsKey($r.Pkg)) { $flags += '前台服务' }
  $wlOwner = if ($u -ge 10000) { 'u0a' + ($u - 10000) } else { "$u" }
  if ($wl.ContainsKey($wlOwner)) {
    $secs = $wl[$wlOwner].sec
    if ($secs -ge 60) {
      if ($secs -ge 3600) { $flags += ('唤醒锁{0:N1}h' -f ($secs / 3600)) }
      else { $flags += ('唤醒锁{0:N0}m' -f ($secs / 60)) }
    }
  }
  $r | Add-Member -NotePropertyName Flags -NotePropertyValue ($flags -join ' ') -Force
  $r | Add-Member -NotePropertyName Stubborn -NotePropertyValue $flags.Count -Force
  $r | Add-Member -NotePropertyName Name -NotePropertyValue (NameOf $r.Pkg) -Force
}

$sorted = $rows | Sort-Object @{Expression='Off';Descending=$true}, @{Expression='Cpu';Descending=$true}, @{Expression='Stubborn';Descending=$true}

# ---------- 对齐输出（中文按双宽算） ----------
function Get-DispWidth([string]$s) {
  $w = 0
  foreach ($ch in $s.ToCharArray()) {
    if ([int][char]$ch -gt 127) { $w += 2 } else { $w += 1 }
  }
  return $w
}
function Fit([string]$s, [int]$w) {
  if ($null -eq $s) { $s = '' }
  if ((Get-DispWidth $s) -gt $w) {
    $acc = 0; $buf = ''
    foreach ($ch in $s.ToCharArray()) {
      $cw = if ([int][char]$ch -gt 127) { 2 } else { 1 }
      if ($acc + $cw -gt $w - 1) { break }
      $buf += $ch; $acc += $cw
    }
    $s = $buf + '…'
  }
  return $s + (' ' * [Math]::Max(0, $w - (Get-DispWidth $s)))
}
function FitR([string]$s, [int]$w) {
  if ($null -eq $s) { $s = '' }
  $cur = Get-DispWidth $s
  if ($cur -ge $w) { return (Fit $s $w) }
  return (' ' * ($w - $cur)) + $s
}

$offTotal = 0.0
foreach ($r in $rows) { $offTotal += $r.Off }

$lineW = 120
Write-Host ''
Write-Host ('─' * $lineW) -ForegroundColor DarkGray
Write-Host (" 榜单　按息屏耗电排　合计 {0:N0} mAh　标记＝它杀不掉的理由" -f $offTotal) -ForegroundColor Yellow
Write-Host ('─' * $lineW) -ForegroundColor DarkGray
Write-Host -NoNewline (' ' + (Fit '序号' 4) + ' ') -ForegroundColor DarkGray
Write-Host -NoNewline ((Fit '应用' 30) + ' ') -ForegroundColor DarkGray
Write-Host -NoNewline ((Fit '包名' 44) + ' ') -ForegroundColor DarkGray
Write-Host -NoNewline ((FitR '息屏mAh' 8) + ' ') -ForegroundColor DarkGray
Write-Host -NoNewline ((FitR 'CPU%' 6) + ' ') -ForegroundColor DarkGray
Write-Host (Fit '标记' 26).TrimEnd() -ForegroundColor DarkGray

$k = 0
foreach ($r in $sorted) {
  if ($r.Off -le 0 -and $r.Cpu -le 0.05 -and $r.Stubborn -eq 0) { continue }
  $k++
  if ($k -gt 30) { break }

  $color = if ($r.Off -ge 100) { 'Red' } elseif ($r.Off -ge 20) { 'Yellow' } else { 'Gray' }
  $markStr = if ($r.Flags) { $r.Flags } else { '' }
  $idx = if ($k -lt 10) { '0' + $k } else { [string]$k }

  Write-Host -NoNewline (' ' + (Fit $idx 4) + ' ') -ForegroundColor DarkGray
  Write-Host -NoNewline ((Fit $r.Name 30) + ' ') -ForegroundColor White
  Write-Host -NoNewline ((Fit $r.Pkg 44) + ' ') -ForegroundColor DarkGray
  Write-Host -NoNewline ((FitR ('{0:N1}' -f $r.Off) 8) + ' ') -ForegroundColor $color
  Write-Host -NoNewline ((FitR ('{0:N2}' -f $r.Cpu) 6) + ' ') -ForegroundColor DarkGray
  Write-Host (Fit $markStr 26).TrimEnd() -ForegroundColor $color
}
Write-Host ('─' * $lineW) -ForegroundColor DarkGray
Write-Host '  标记说明：常驻=persistent  白名单=省电策略豁免  前台服务=常驻通知  唤醒锁=拿着 wakelock' -ForegroundColor DarkGray

# ---------- 杀不死测试 ----------
if ($Kill) {
  Write-Host ''
  Write-Host '[!] 接下来真的 force-stop，只动第三方，系统的一个不碰。' -ForegroundColor Red
  $ok = Read-Host '继续? [y/N]'
  if ($ok -match '^[yY]') {
    $cand = $sorted | Where-Object { $_.Pkg -notmatch '^(android|com\.android|com\.miui|com\.xiaomi|com\.google|com\.qti)' } | Select-Object -First 8
    foreach ($r in $cand) {
      $p = $r.Pkg
      $before = (Sh "pidof $p").Trim()
      if (-not $before) { continue }
      Write-Host ("  杀 {0} …" -f $p)
      Sh "am force-stop $p" | Out-Null
      Start-Sleep -Seconds 6
      $after = (Sh "pidof $p").Trim()
      if ($after) {
        Write-Host ("    -> 复活了（pid {0}），杀不死" -f $after) -ForegroundColor Red
        $r | Add-Member -NotePropertyName Revived -NotePropertyValue $true -Force
      } else {
        Write-Host '    -> 没活过来，能杀' -ForegroundColor Green
        $r | Add-Member -NotePropertyName Revived -NotePropertyValue $false -Force
      }
    }
  }
}

# ---------- 落盘 ----------
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$out = Join-Path $PSScriptRoot ("息屏耗电-{0}.md" -f $stamp)
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("# 息屏耗电与顽固进程（$model）")
[void]$sb.AppendLine('')
[void]$sb.AppendLine("- 时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
[void]$sb.AppendLine("- 设备：$model / Android $osver $osname")
[void]$sb.AppendLine("- 采样：$(if($Sample -gt 0){"${Sample} 秒平均"}else{'单次快照'})")
[void]$sb.AppendLine('')
[void]$sb.AppendLine('| 应用 | 包名 | 息屏mAh | CPU% | 顽固分 | 标记 | 杀不死 |')
[void]$sb.AppendLine('|---|---|---:|---:|---:|---|---|')
foreach ($r in $sorted) {
  $rev = ''
  if ($r.PSObject.Properties['Revived']) { $rev = if ($r.Revived) { '是' } else { '否' } }
  [void]$sb.AppendLine("| $($r.Name) | $($r.Pkg) | $($r.Off) | $($r.Cpu) | $($r.Stubborn) | $($r.Flags) | $rev |")
}
[System.IO.File]::WriteAllText($out, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
Write-Host ''
Write-Host "[+] 落盘：$out" -ForegroundColor Green
