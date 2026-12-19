# app-scan.ps1 —— 秒扫本机 App 清单
# 用法：
#   .\app-scan.ps1            只列第三方（默认，几十行）
#   .\app-scan.ps1 -All       连系统包一起列（三百多行，直接滚屏）
#   .\app-scan.ps1 -FetchNames  慢模式：给没名字的第三方拉 APK 用 aapt2 补名字，补完写进缓存
#
# 为什么快：Android 15 以后 dumpsys package 里不再输出 applicationLabel，
# 唯一还算快的路子是把名字记在本地缓存里（app-names.json），扫的时候直接查。
# 查不到的留空，不为了一个名字去 pull 几十兆的 APK。

param(
  [switch]$All,
  [switch]$FetchNames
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

$CACHE_FILE = Join-Path $PSScriptRoot 'app-names.json'

$AAPT2 = @(
  (Get-Command aapt2 -ErrorAction SilentlyContinue).Source,
  (Join-Path $PSScriptRoot 'aapt2.exe'),
  (Join-Path $PSScriptRoot 'platform-tools\aapt2.exe')
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1

function Load-Cache {
  $h = @{}
  if (Test-Path $CACHE_FILE) {
    try {
      $o = Get-Content $CACHE_FILE -Raw -Encoding UTF8 | ConvertFrom-Json
      foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = [string]$p.Value }
    } catch { }
  }
  return $h
}

function Save-Cache($h) {
  $ordered = [ordered]@{}
  foreach ($k in ($h.Keys | Sort-Object)) { $ordered[$k] = $h[$k] }
  $json = $ordered | ConvertTo-Json -Depth 3
  [System.IO.File]::WriteAllText($CACHE_FILE, $json, (New-Object System.Text.UTF8Encoding($false)))
}

Write-Host '========== App 快扫 ==========' -ForegroundColor Cyan

& $ADB get-state 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Host '[i] 没摸到设备，kill-server 重试一次…'
  & $ADB kill-server 2>$null | Out-Null
  Start-Sleep -Milliseconds 600
  & $ADB get-state 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0) {
    Write-Host '[!] 还是没有设备。查数据线、USB 调试授权，或者先 adb connect。'
    Read-Host '按回车退出' | Out-Null
    exit 1
  }
}

$model = (& $ADB shell getprop ro.product.model 2>$null | Out-String).Trim()
$osver = (& $ADB shell getprop ro.build.version.release 2>$null | Out-String).Trim()
$osname = (& $ADB shell getprop ro.mi.os.version.name 2>$null | Out-String).Trim()
Write-Host "[i] 设备: $model / Android $osver $osname"

$t0 = Get-Date
$allPkgs = @((& $ADB shell 'pm list packages' 2>$null) | ForEach-Object { $_.Replace('package:', '').Trim() } | Where-Object { $_ })
$thirdPkgs = @((& $ADB shell 'pm list packages -3' 2>$null) | ForEach-Object { $_.Replace('package:', '').Trim() } | Where-Object { $_ })
if ($allPkgs.Count -eq 0) {
  Write-Host '[!] 包列表抓空了，设备掉线了？'
  exit 1
}

$cache = Load-Cache
$thirdSet = @{}
foreach ($p in $thirdPkgs) { $thirdSet[$p] = 1 }

$rows = foreach ($p in $allPkgs) {
  $kind = if ($thirdSet.ContainsKey($p)) { '第三方' } else { '系统' }
  $name = if ($cache.ContainsKey($p)) { $cache[$p] } else { '' }
  [pscustomobject]@{ Kind = $kind; Pkg = $p; Name = $name }
}

$sys = @($rows | Where-Object Kind -eq '系统' | Sort-Object Pkg)
$tp = @($rows | Where-Object Kind -eq '第三方' | Sort-Object Name, Pkg)

function Show-Group($title, $list) {
  Write-Host ''
  Write-Host "---- $title（$($list.Count)）----" -ForegroundColor Yellow
  $i = 0
  foreach ($r in $list) {
    $i++
    $n = if ($r.Name) { $r.Name } else { '(未命名)' }
    Write-Host ("  {0,3}. {1,-28} {2}" -f $i, $n, $r.Pkg)
  }
}

Show-Group '第三方' $tp
if ($All) { Show-Group '系统预装' $sys }
else { Write-Host ''; Write-Host "[i] 系统预装还有 $($sys.Count) 个，加 -All 一起列。" -ForegroundColor DarkGray }

# ---- 可选：慢补名字 ----
if ($FetchNames) {
  $need = @($tp | Where-Object { -not $_.Name } | ForEach-Object { $_.Pkg })
  if ($need.Count -eq 0) {
    Write-Host ''
    Write-Host '[i] 第三方的名字都是全的，不用补。'
  }
  elseif (-not $AAPT2) {
    Write-Host ''
    Write-Host '[!] 找不到 aapt2，补不了名字。把它放到脚本旁边，或者装进 PATH。'
  }
  else {
    Write-Host ''
    Write-Host "[i] 要补 $($need.Count) 个名字，一个个拉 APK 解析，慢是正常的…" -ForegroundColor DarkGray
    $tmp = Join-Path $env:TEMP 'appscan_apk'
    if (-not (Test-Path $tmp)) { New-Item -ItemType Directory -Force -Path $tmp | Out-Null }
    $n = 0
    foreach ($p in $need) {
      $n++
      Write-Progress -Activity '补名字' -Status "$n / $($need.Count) : $p" -PercentComplete ([int](100 * $n / $need.Count))
      $raw = (& $ADB shell "pm path $p" 2>$null) | Out-String
      $apks = @($raw -split "`r?`n" | ForEach-Object { $_.Trim().Replace('package:', '') } | Where-Object { $_ -like '*.apk' })
      if ($apks.Count -eq 0) { continue }
      $dest = Join-Path $tmp ("probe_{0}.apk" -f $PID)
      & $ADB pull $apks[0] $dest 2>$null | Out-Null
      if (-not (Test-Path $dest)) { continue }
      $bad = (& $AAPT2 dump badging $dest 2>$null) | Out-String
      if ($bad -match "application-label:'([^']+)'") {
        $cache[$p] = $Matches[1]
        Write-Host ("  + {0} => {1}" -f $p, $Matches[1])
      }
      Remove-Item $dest -Force -ErrorAction SilentlyContinue
    }
    Write-Progress -Activity '补名字' -Completed
    Save-Cache $cache
    Write-Host "[+] 名字已写回缓存：$CACHE_FILE"
  }
}

# ---- 落盘 ----
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$out = Join-Path $PSScriptRoot ("App清单-{0}.md" -f $stamp)
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("# App 清单（$model）")
[void]$sb.AppendLine('')
[void]$sb.AppendLine("- 生成时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
[void]$sb.AppendLine("- 设备：$model / Android $osver $osname")
[void]$sb.AppendLine("- 共 $($rows.Count) 个包：第三方 $($tp.Count) ＋ 系统 $($sys.Count)")
[void]$sb.AppendLine('')
[void]$sb.AppendLine("## 第三方（$($tp.Count)）")
[void]$sb.AppendLine('')
[void]$sb.AppendLine('| 应用名 | 包名 |')
[void]$sb.AppendLine('|---|---|')
foreach ($r in $tp) { [void]$sb.AppendLine("| $($r.Name) | ``$($r.Pkg)`` |") }
[void]$sb.AppendLine('')
[void]$sb.AppendLine("## 系统预装（$($sys.Count)）")
[void]$sb.AppendLine('')
[void]$sb.AppendLine('| 应用名 | 包名 |')
[void]$sb.AppendLine('|---|---|')
foreach ($r in $sys) { [void]$sb.AppendLine("| $($r.Name) | ``$($r.Pkg)`` |") }
[System.IO.File]::WriteAllText($out, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))

$dt = ((Get-Date) - $t0).TotalSeconds
Write-Host ''
Write-Host ("[+] 用时 {0:N1} 秒，清单已落盘：{1}" -f $dt, $out) -ForegroundColor Green
