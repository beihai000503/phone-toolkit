# 澎湃4 Debloat 助手 v1.0
# 用法：双击 澎湃Debloat助手.cmd，或 pengpai-debloat.ps1 [-ScanOnly]
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ADB = @(
  (Get-Command adb -ErrorAction SilentlyContinue).Source,
  "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe",
  "$env:ProgramFiles\platform-tools\adb.exe",
  "C:\platform-tools\adb.exe"
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $ADB) { Write-Host "[!] 没找到 adb，装 platform-tools 并加进 PATH"; Read-Host "回车退出" | Out-Null; exit 1 }

# ============ 名单区 ============
# 复活监控：之前主动卸掉的，OTA 后先看爬没爬回来
$WATCH = @(
  'com.xiaomi.joyose','com.miui.analytics','com.sohu.inputmethod.sogou.xiaomi',
  'com.baidu.input_mi','com.iflytek.inputmethod.miui','com.miui.securityinputmethod','com.android.vending')

# 待卸清单：小红书清单里本机还在的（小爱/语音段标[谨慎]）
$TODO = @(
  'com.miui.systemAdSolution','com.miui.video','com.miui.player','com.android.quicksearchbox',
  'com.miui.greenguard','com.miui.bugreport','com.xiaomi.ab','com.miui.miservice','com.android.email',
  'com.miui.aod','com.miui.misound','com.miui.accessibility','com.xiaomi.migameservice',
  'com.miui.contentextension','com.xiaomi.mirror','com.xiaomi.mi_connect_service','com.milink.service',
  'com.miui.mishare.connectivity','org.mipay.android.manager','com.xiaomi.payment','com.miui.tsmclient',
  'com.miui.nextpay','com.miui.carlink','com.xiaomi.digitalkey','com.xiaomi.mis',
  'com.android.printspooler','com.android.bips','com.mediatek.voicecommand','com.xiaomi.aireco',
  'com.xiaomi.aiasst.service','com.xiaomi.aiasst.vision','com.xiaomi.aicr','com.miui.voicetrigger','com.miui.voiceassist')

# 卡闸名单：--user 0 / disable 被澎湃4拦死，只报告，动手靠暴力工具
$GATED = @(
  'com.miui.powerkeeper','com.xiaomi.type','com.xiaomi.macro','com.miui.touchassistant','com.xiaomi.barrage',
  'com.google.android.gms','com.google.android.gsf','com.google.android.configupdater',
  'com.google.android.printservice.recommendation','com.google.android.accessibility.switchaccess',
  'com.google.android.gms.location.history')

# 保护名单（永不碰）：webview / documentsui / 一切 .overlay 与 .resources

$NAME = @{
  'com.xiaomi.joyose'='Joyose 温控游戏加速'; 'com.miui.analytics'='行为分析上报'
  'com.sohu.inputmethod.sogou.xiaomi'='搜狗输入法小米版'; 'com.baidu.input_mi'='百度输入法小米版'
  'com.iflytek.inputmethod.miui'='讯飞输入法小米版'; 'com.miui.securityinputmethod'='小米安全键盘'
  'com.android.vending'='Play商店'; 'com.miui.systemAdSolution'='小米系统广告'
  'com.miui.video'='小米视频'; 'com.miui.player'='音乐'; 'com.android.quicksearchbox'='桌面搜索框'
  'com.miui.greenguard'='家人守护'; 'com.miui.bugreport'='用户反馈'; 'com.xiaomi.ab'='售后支持'
  'com.miui.miservice'='服务与反馈'; 'com.android.email'='电子邮件'; 'com.miui.aod'='息屏与锁屏编辑'
  'com.miui.misound'='音质音效'; 'com.miui.accessibility'='小米闻声无障碍'; 'com.xiaomi.migameservice'='游戏高能时刻'
  'com.miui.contentextension'='传送门'; 'com.xiaomi.mirror'='跨屏协同MIUI+'; 'com.xiaomi.mi_connect_service'='小米互联通信'
  'com.milink.service'='妙享中心互联互通'; 'com.miui.mishare.connectivity'='小米互传'
  'org.mipay.android.manager'='MipayService'; 'com.xiaomi.payment'='米币支付'; 'com.miui.tsmclient'='小米智能卡'
  'com.miui.nextpay'='智能卡网页组件'; 'com.miui.carlink'='CarWith'; 'com.xiaomi.digitalkey'='数字钥匙框架'
  'com.xiaomi.mis'='小米汽车互联'; 'com.android.printspooler'='系统打印服务'; 'com.android.bips'='无线打印服务'
  'com.mediatek.voicecommand'='联发科语音控制'; 'com.xiaomi.aireco'='小爱建议'
  'com.xiaomi.aiasst.service'='AI通话小爱通话'; 'com.xiaomi.aiasst.vision'='翻译'
  'com.xiaomi.aicr'='澎湃AI引擎[景深壁纸依赖]'; 'com.miui.voicetrigger'='语音唤醒'
  'com.miui.voiceassist'='小爱同学/超级小爱[谨慎]'
  'com.miui.powerkeeper'='电量和性能[卡闸]'; 'com.xiaomi.type'='超级小爱输入法[卡闸]'
  'com.xiaomi.macro'='自动连招[卡闸]'; 'com.miui.touchassistant'='悬浮球[卡闸]'; 'com.xiaomi.barrage'='弹幕通知[卡闸]'
  'com.google.android.gms'='Google服务框架GMS[卡闸]'; 'com.google.android.gsf'='Google服务框架GSF[卡闸]'
  'com.google.android.configupdater'='谷歌配置更新器[卡闸]'; 'com.google.android.printservice.recommendation'='打印推荐[卡闸]'
  'com.google.android.accessibility.switchaccess'='Switch Access无障碍[卡闸]'; 'com.google.android.gms.location.history'='位置历史[卡闸]'
}

# ============ 自检 ============
Write-Host '============ 澎湃4 Debloat 助手 ============'
Write-Host ''
& $ADB get-state 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Host '[i] 第一遍没摸到设备，佳佳的脚本自己 kill-server 重试一次…'
  & $ADB kill-server 2>$null | Out-Null
  Start-Sleep -Milliseconds 600
  & $ADB get-state 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-Host '[!] 还是没设备。查线（数据线非充电线）、手机USB调试授权、或 adb connect。'; Read-Host '按回车退出' | Out-Null; exit 1 }
}

# 机型核对：名单是按小米13澎湃4做的，换机必须确认
$model = (& $ADB shell getprop ro.product.model 2>$null | Out-String).Trim()
$osver = (& $ADB shell getprop ro.build.version.release 2>$null | Out-String).Trim()
Write-Host "[i] 当前设备: $model (Android $osver)"
if ($model -ne '2211133C') {
  Write-Host '[!] 注意：名单是按小米13/澎湃4编的，这台不是。包名可能对不上，卸错伤无辜。'
  $ok = Read-Host '确定就在这台上跑? [y/N]'
  if ($ok -notmatch '^[yY]') { exit 0 }
}

$ROOT = $false
$idOut = & $ADB shell su -c id 2>$null
if ($idOut -match 'uid=0') { $ROOT = $true }
if ($ROOT) { Write-Host '[+] root 在线（KernelSU）' } else { Write-Host '[!] 无 root：降级普通 shell，澎湃4 上多半卸不动，仅供检测' }

function Refresh-Lists {
  $script:LIVE = & $ADB shell pm list packages 2>$null
  $script:ALL = if ($ROOT) { & $ADB shell su -c 'pm list packages -u' 2>$null } else { & $ADB shell pm list packages -u 2>$null }
}
function Get-Status([string]$pkg) {
  if ($LIVE -contains "package:$pkg") { '[现役 ]' }
  elseif ($ALL -contains "package:$pkg") { '[已卸残]' }
  else { '[没有 ]' }
}
function Show-List([string]$title, $pkgs) {
  Write-Host ''; Write-Host "---- $title ----"
  foreach ($p in $pkgs) { Write-Host ("  {0}  {1}  {2}" -f (Get-Status $p), $p, $NAME[$p]) }
}
function Uninstall-One([string]$pkg) {
  if ($LIVE -notcontains "package:$pkg") {
    if ($ALL -contains "package:$pkg") { Write-Host "  [i] $pkg 本机只剩卸载残留，user0 没装，跳过" }
    else { Write-Host "  [i] $pkg 这台机器根本没这个包，跳过" }
    $script:SKIP_COUNT++
    return
  }
  Write-Host "  卸 $pkg ..."
  if ($ROOT) { & $ADB shell su -c "cmd package uninstall --user 0 $pkg" }
  else { & $ADB shell cmd package uninstall --user 0 $pkg }
}

$AAPT2 = @(
  (Get-Command aapt2 -ErrorAction SilentlyContinue).Source,
  (Join-Path $PSScriptRoot "aapt2.exe")
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
$APKTMP = Join-Path $env:TEMP 'debloat_apk'
function Prepare-Bulk {
  if ($script:BULK_DONE) { return }
  $script:PKGAPK = @{}
  $rawf = & $ADB shell pm list packages -f 2>$null | Out-String
  foreach ($l in ($rawf -split "`r?`n")) {
    $t = $l.Trim()
    if ($t -match '^package:(.+)=(\w[\w.]*)$') { $script:PKGAPK[$Matches[2]] = $Matches[1].Trim() }
  }
  $script:LAUNCHSET = @{}
  $rawl = & $ADB shell cmd package query-activities --components -a android.intent.action.MAIN -c android.intent.category.LAUNCHER 2>$null | Out-String
  foreach ($l in ($rawl -split "`r?`n")) {
    $t = $l.Trim()
    if ($t -match '^([\w.]+)/') { $script:LAUNCHSET[$Matches[1]] = 1 }
  }
  if ($script:PKGAPK.Count -gt 0) { $script:BULK_DONE = $true }
}
function Get-Label([string]$pkg) {
  if (-not $script:LABELCACHE) { $script:LABELCACHE = @{} }
  if ($script:LABELCACHE.ContainsKey($pkg)) { return $script:LABELCACHE[$pkg] }
  Prepare-Bulk
  $lab = ''
  # 没启动图标、名单里也没存名——多半是 overlay/资源马甲，一发 adb 都不敲
  if ($script:LAUNCHSET.Count -gt 0 -and -not $script:LAUNCHSET.ContainsKey($pkg) -and -not $NAME.ContainsKey($pkg)) {
    $script:LABELCACHE[$pkg] = '(无名马甲)'
    return '(无名马甲)'
  }
  # 路1：dumpsys（老MIUI有 applicationLabel，Android15 没有）
  $d = & $ADB shell dumpsys package $pkg 2>$null | Out-String
  if ($d -match "applicationLabel='([^']+)'") { $lab = $Matches[1] }
  # 路2：pull base.apk + 本机 aapt2 badging（路径优先用批量拿好的）
  if (-not $lab -and -not $NAME.ContainsKey($pkg) -and (Test-Path $AAPT2)) {
    if (-not (Test-Path $APKTMP)) { New-Item -ItemType Directory -Force -Path $APKTMP | Out-Null }
    if ($script:PKGAPK.ContainsKey($pkg)) { $apks = @($script:PKGAPK[$pkg]) }
    else {
      $raw = (& $ADB shell pm path $pkg 2>$null) | Out-String
      $apks = @($raw -split "`r?`n" | ForEach-Object { $_.Trim().Replace('package:','') } | Where-Object { $_ -like '*.apk' })
    }
    $dest = Join-Path $APKTMP ("probe_{0}.apk" -f $PID)
    foreach ($a in $apks) {
      if (Test-Path $dest) { Remove-Item $dest -Force -ErrorAction SilentlyContinue }
      $null = & $ADB pull $a $dest 2>&1
      if (-not (Test-Path $dest)) { continue }
      $b = & $AAPT2 dump badging $dest 2>$null | Out-String
      if ($b -match "application-label:\s*'([^']+)'") { $lab = $Matches[1]; Remove-Item $dest -Force -ErrorAction SilentlyContinue; break }
      Remove-Item $dest -Force -ErrorAction SilentlyContinue
    }
  }
  # 路3：名单里存的中文名兜底
  if (-not $lab -and $NAME.ContainsKey($pkg)) { $lab = $NAME[$pkg] }
  if (-not $lab) { $lab = '(无名马甲)' }
  $script:LABELCACHE[$pkg] = $lab
  return $lab
}
function Get-DispWidth([string]$s) {
  $w = 0
  foreach ($ch in $s.ToCharArray()) {
    $c = [int]$ch
    if (($c -ge 0x1100 -and $c -le 0x115F) -or ($c -ge 0x2E80 -and $c -le 0x303E) -or
        ($c -ge 0x3041 -and $c -le 0x33FF) -or ($c -ge 0x3400 -and $c -le 0x4DBF) -or
        ($c -ge 0x4E00 -and $c -le 0x9FFF) -or ($c -ge 0xA000 -and $c -le 0xA4CF) -or
        ($c -ge 0xAC00 -and $c -le 0xD7A3) -or ($c -ge 0xF900 -and $c -le 0xFAFF) -or
        ($c -ge 0xFE30 -and $c -le 0xFE6F) -or ($c -ge 0xFF00 -and $c -le 0xFF60) -or
        ($c -ge 0xFFE0 -and $c -le 0xFFE6)) { $w += 2 } else { $w += 1 }
  }
  return $w
}
function Pad-D([string]$s, [int]$w) {
  $pad = $w - (Get-DispWidth $s)
  if ($pad -lt 1) { $pad = 1 }
  return $s + (' ' * $pad)
}
function Get-CompareList {
  $seen = [ordered]@{}
  foreach ($p in ($WATCH + $TODO + $GATED)) {
    if (-not $seen.Contains($p)) { $seen[$p] = 1 }
  }
  return @($seen.Keys)
}
function Show-Compare {
  if (-not $script:LABELCACHE) { $script:LABELCACHE = @{} }
  Refresh-Lists
  $list = Get-CompareList
  $script:COMPARE_LIST = $list
  Write-Host ''; Write-Host '---- 底稿对照 ----'
  Write-Host ('  ' + (Pad-D '编号' 8) + (Pad-D '包名' 48) + (Pad-D '应用名' 34) + '有没有')
  $i = 0
  foreach ($p in $list) {
    $i++
    $st = if ($LIVE -contains "package:$p") { '有' } elseif ($ALL -contains "package:$p") { '卸过残留' } else { '没有' }
    Write-Host ('  ' + (Pad-D ('{0:D2}' -f $i) 8) + (Pad-D $p 48) + (Pad-D (Get-Label $p) 34) + $st)
  }
  $nHave = @($list | Where-Object { $LIVE -contains "package:$_" }).Count
  Write-Host ''
  Write-Host ("[i] 三张名单共 {0} 个包：现役 {1} 个，其余没装或已卸。" -f $list.Count, $nHave)
}

function Export-FullList {
  Write-Host ''; Write-Host '[i] 全量扫描开始：先拉包列表…'
  $allPkgs  = @((& $ADB shell pm list packages 2>$null) | ForEach-Object { $_.Replace('package:','').Trim() } | Where-Object { $_ })
  $thirdSet = @((& $ADB shell pm list packages -3 2>$null) | ForEach-Object { $_.Replace('package:','').Trim() } | Where-Object { $_ })
  if ($allPkgs.Count -eq 0) { Write-Host '[!] 列表抓空了（设备又掉了？），本次不落盘。'; return }
  $n = 0
  $rows = foreach ($p in $allPkgs) {
    $n++
    Write-Progress -Activity '全量扫描' -Status "$n / $($allPkgs.Count) : $p" -PercentComplete ([int](100 * $n / $allPkgs.Count))
    Write-Host ("  [{0}/{1}] 抓 {2}" -f $n, $allPkgs.Count, $p)
    $kind = if ($thirdSet -contains $p) { '第三方' } else { '系统' }
    [pscustomobject]@{ Name = (Get-Label $p); Pkg = $p; Kind = $kind }
  }
  Write-Progress -Activity '全量扫描' -Completed
  $rows = $rows | Sort-Object Kind, Name
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $out = Join-Path $PSScriptRoot ("全量App清单-{0}.md" -f $stamp)
  $sys = @($rows | Where-Object Kind -eq '系统')
  $tp  = @($rows | Where-Object Kind -eq '第三方')
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.AppendLine("# 全量App清单（$model）")
  [void]$sb.AppendLine('')
  [void]$sb.AppendLine("- 生成时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
  [void]$sb.AppendLine("- 设备：$model / Android $osver")
  [void]$sb.AppendLine("- 共 $($rows.Count) 个包：系统 $($sys.Count) ＋ 第三方 $($tp.Count)")
  [void]$sb.AppendLine('')
  [void]$sb.AppendLine('## 第三方（' + $tp.Count + '）')
  [void]$sb.AppendLine('')
  [void]$sb.AppendLine('| 应用名 | 包名 |')
  [void]$sb.AppendLine('|---|---|')
  foreach ($r in $tp) { [void]$sb.AppendLine("| $($r.Name) | ``$($r.Pkg)`` |") }
  [void]$sb.AppendLine('')
  [void]$sb.AppendLine('## 系统预装（' + $sys.Count + '）')
  [void]$sb.AppendLine('')
  [void]$sb.AppendLine('| 应用名 | 包名 |')
  [void]$sb.AppendLine('|---|---|')
  foreach ($r in $sys) { [void]$sb.AppendLine("| $($r.Name) | ``$($r.Pkg)`` |") }
  [System.IO.File]::WriteAllText($out, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
  Write-Host ''
  Write-Host "[+] 落盘完成：$out"
}

# ============ 菜单 ============
if ($args -contains '-ScanOnly') {
  Refresh-Lists
  Show-List '复活监控名单' $WATCH
  Show-List '待卸清单' $TODO
  Show-List '卡闸名单（交给暴力工具）' $GATED
  exit 0
}
if ($args -contains '-CompareOnly') { Show-Compare; exit 0 }
if ($args -contains '-FullScan') { Export-FullList; exit 0 }

while ($true) {
  Write-Host ''
  Write-Host '[1] 自动检测 —— 三张名单全包状态'
  Write-Host '[2] 补卸复活名单 —— 只办爬回来的那批'
  Write-Host '[3] 补卸待卸清单 —— 只办小红书扒来的那批'
  Write-Host '[4] 一键全补 —— 复活+待卸两批一起'
  Write-Host '[5] 逐项确认 —— 一个一个问你要不要卸'
  Write-Host '[6] 底稿对照 —— 三张名单并排：包名|应用名|有没有'
  Write-Host '[7] 全量扫描 —— 本机所有App：应用名+包名，自动落盘md'
  Write-Host '[8] 退出'
  $c = Read-Host '选一个 [1-8]'
  switch ($c) {
    '1' { Refresh-Lists; Show-List '复活监控名单' $WATCH; Show-List '待卸清单' $TODO; Show-List '卡闸名单（交给暴力工具）' $GATED }
    '2' { Refresh-Lists; $script:SKIP_COUNT=0; Write-Host ''; foreach ($p in $WATCH) { Uninstall-One $p }; Write-Host "[i] 本批 $($WATCH.Count) 个，跳过没装的 $script:SKIP_COUNT 个。" }
    '3' { Refresh-Lists; $script:SKIP_COUNT=0; Write-Host ''; foreach ($p in $TODO) { Uninstall-One $p }; Write-Host "[i] 本批 $($TODO.Count) 个，跳过没装的 $script:SKIP_COUNT 个。" }
    '4' {
      Refresh-Lists
      $script:SKIP_COUNT=0
      foreach ($p in ($WATCH + $TODO)) { Uninstall-One $p }
      Write-Host "[i] 本批 $(($WATCH + $TODO).Count) 个，跳过没装的 $script:SKIP_COUNT 个。"
      Write-Host ''; Write-Host '[i] 卡闸名单没自动跑——--user 0 对它们是白费劲，留给工具。'
    }
    '5' {
      Refresh-Lists
      Write-Host ''
      Write-Host '[5] 逐项确认：选方式'
      Write-Host '  [1] 编号点菜 —— 看表敲编号，多个用逗号，a=全部现役'
      Write-Host '  [2] 一个一个问 —— 逐个 y/N'
      Write-Host '  [3] 退出 —— 回上级菜单'
      $m = Read-Host '选一个 [1-3]'
      if ($m -notmatch '^[12]$') { continue }
      if ($m -match '^1$') {
        Show-Compare | Out-Null
        Write-Host ''
        Write-Host '输入要卸的编号（多个用逗号，a=全部现役，回车跳过）：'
        $sel = Read-Host '>'
        if (-not $sel) { continue }
        $targets = @()
        if ($sel -match '^[aA]$') { $targets = @($script:COMPARE_LIST | Where-Object { $LIVE -contains "package:$_" }) }
        else {
          foreach ($n in ($sel -split '[,，\s]+')) {
            if ($n -match '^\d+$') {
              $idx = [int]$n
              if ($idx -ge 1 -and $idx -le $script:COMPARE_LIST.Count) { $targets += $script:COMPARE_LIST[$idx-1] }
              else { Write-Host "[!] 编号 $n 超出范围，跳过" }
            }
          }
        }
        foreach ($p in $targets) {
          if ($LIVE -notcontains "package:$p") { Write-Host "[i] $p 本来就没装，跳过"; continue }
          Uninstall-One $p
        }
      }
      else {
        foreach ($p in $TODO) {
          if ($LIVE -notcontains "package:$p") { continue }
          Write-Host ''; Write-Host "现役: $p  [$($NAME[$p])]"
          $y = Read-Host '卸掉? [y/N]'
          if ($y -match '^[yY]') { Uninstall-One $p }
        }
      }
    }
    '6' { Show-Compare }
    '7' { Export-FullList }
    '8' { exit 0 }
  }
}
