# 验证与原版小狼毫同时安装、升级和卸载时互不影响。会改动系统，只在开发虚拟机上运行，需要管理员权限。
# 安装程序要为当前用户注册输入法，必须在登录的桌面中运行，见 scripts/remote-desktop.sh。
param([Parameter(Mandatory)][string]$Ours, [Parameter(Mandatory)][string]$Stock)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$script:failures = 0

function Check($name, $condition, $detail = '') {
  if ($condition) { Write-Host "通过  $name" } else { $script:failures++; Write-Host "失败  $name  $detail" }
}
function Run($path, $arguments) {
  # Start-Process -Wait 会连安装程序启动的服务一起等，永远不会返回。
  $process = Start-Process -PassThru $path $arguments
  $null = $process.Handle
  if (-not $process.WaitForExit(240000)) { throw "超时：$path" }
  $process.ExitCode
}
function Read-Key($path) {
  $key = Get-Item -LiteralPath "Registry::$path" -ErrorAction SilentlyContinue
  if (-not $key) { return '(无)' }
  ($key.GetValueNames() | Sort-Object | ForEach-Object { "$_=$($key.GetValue($_))" }) -join '; '
}
$products = @{
  stock = @{ Clsid = '{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}'; Dll = 'weasel.dll'; Server = 'WeaselServer'; Run = 'WeaselServer'; Uninstall = 'WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Weasel'; Key = 'Rime\Weasel' }
  ours = @{ Clsid = '{A67B0BA5-D9FD-409B-953A-4F0CA576EDE9}'; Dll = 'rimewindows.dll'; Server = 'RimeWindowsServer'; Run = 'RimeWindowsServer'; Uninstall = 'Microsoft\Windows\CurrentVersion\Uninstall\rime-windows'; Key = 'rime-windows' }
}
# 一个产品在系统中的全部痕迹，用来比较操作前后是否变化。
function Snapshot($name) {
  $p = $products[$name]
  $run = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run').($p.Run)
  $tips = (Get-WinUserLanguageList | ForEach-Object { $_.InputMethodTips } | Where-Object { $_ -like "*$($p.Clsid)*" }) -join ','
  [ordered]@{
    机器设置 = Read-Key "HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\$($p.Key)"
    用户设置 = Read-Key "HKEY_CURRENT_USER\Software\$($p.Key)"
    卸载项 = Read-Key "HKEY_LOCAL_MACHINE\SOFTWARE\$($p.Uninstall)"
    启动项 = "$run"
    COM64 = Read-Key "HKEY_LOCAL_MACHINE\SOFTWARE\Classes\CLSID\$($p.Clsid)\InprocServer32"
    COM32 = Read-Key "HKEY_LOCAL_MACHINE\SOFTWARE\Classes\WOW6432Node\CLSID\$($p.Clsid)\InprocServer32"
    文字服务 = [string](Test-Path "HKLM:\SOFTWARE\Microsoft\CTF\TIP\$($p.Clsid)")
    语言列表 = $tips
    DLL64 = (Get-FileHash "$env:WINDIR\System32\$($p.Dll)" -ErrorAction SilentlyContinue).Hash
    DLL32 = (Get-FileHash "$env:WINDIR\SysWOW64\$($p.Dll)" -ErrorAction SilentlyContinue).Hash
    服务 = [string][bool](Get-Process $p.Server -ErrorAction SilentlyContinue)
  }
}
function Compare-Snapshot($step, $before, $after) {
  $changed = $before.Keys | Where-Object { $before[$_] -ne $after[$_] }
  Check "$step：另一个输入法没有变化" (-not $changed) (($changed | ForEach-Object { "$_ [$($before[$_])] -> [$($after[$_])]" }) -join ' | ')
}
function Check-Installed($name, $label) {
  $s = Snapshot $name
  $missing = $s.Keys | Where-Object { -not $s[$_] -or $s[$_] -in '(无)', 'False' }
  Check "$label 安装完整" (-not $missing) ($missing -join ',')
}
function Check-Removed($name, $label) {
  $s = Snapshot $name
  # 用户设置保留。原版卸载时会留下文字服务的注册项，是它自己的问题。
  $kept = if ($name -eq 'stock') { '用户设置', '文字服务' } else { , '用户设置' }
  $left = $s.Keys | Where-Object { $_ -notin $kept -and $s[$_] -and $s[$_] -notin '(无)', 'False' }
  Check "$label 卸载干净" (-not $left) (($left | ForEach-Object { "$_=$($s[$_])" }) -join ' | ')
}
function Get-OursRoot { (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows').WeaselRoot }
function Get-StockRoot { (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Rime\Weasel').WeaselRoot }
# 卸载程序默认会复制自己再运行，原进程立即结束；_?= 让它留在原位，才能等到完成。
function Remove-Ours { $root = Get-OursRoot; Run "$root\uninstall.exe" "/S _?=$root"; Start-Sleep 2; Remove-Item -Recurse -Force $root -ErrorAction SilentlyContinue }
function Remove-Stock { $root = Get-StockRoot; Run "$root\uninstall.exe" "/S _?=$root"; Start-Sleep 2 }

Write-Host '== 先装原版，再装我们的'
Check '原版安装' ((Run $Stock '/S') -eq 0); Start-Sleep 5
Check-Installed stock '原版'
$stockUser = (Get-ChildItem "$env:APPDATA\Rime" -File | Sort-Object Name | Get-FileHash).Hash -join ','
$before = Snapshot stock
$timer = [Diagnostics.Stopwatch]::StartNew()
$code = Run $Ours '/S'
Check '我们的安装' ($code -eq 0) $code
Write-Host "      用时 $([int]$timer.Elapsed.TotalSeconds) 秒"
Start-Sleep 5
Check-Installed ours '我们的'
Compare-Snapshot '安装我们的' $before (Snapshot stock)
Check '原版的用户目录没有变化' ($stockUser -eq ((Get-ChildItem "$env:APPDATA\Rime" -File | Sort-Object Name | Get-FileHash).Hash -join ','))
Check '万象已部署' (Test-Path "$env:LOCALAPPDATA\rime-windows\user\build\wanxiang.schema.yaml")

Write-Host '== 分别覆盖安装'
$before = Snapshot stock
Check '覆盖安装我们的' ((Run $Ours '/S') -eq 0); Start-Sleep 5
Check-Installed ours '我们的'
Compare-Snapshot '覆盖安装我们的' $before (Snapshot stock)
$before = Snapshot ours
Check '覆盖安装原版' ((Run $Stock '/S') -eq 0); Start-Sleep 5
Compare-Snapshot '覆盖安装原版' $before (Snapshot ours)

Write-Host '== 卸载原版，保留我们的'
$before = Snapshot ours
Check '卸载原版' ((Remove-Stock) -eq 0)
Check-Removed stock '原版'
Compare-Snapshot '卸载原版' $before (Snapshot ours)

Write-Host '== 重装原版，再卸载我们的'
Check '重装原版' ((Run $Stock '/S') -eq 0); Start-Sleep 5
$before = Snapshot stock
Check '卸载我们的' ((Remove-Ours) -eq 0)
Check-Removed ours '我们的'
Check '删除后台同步的启动项' (-not (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run').RimeWindowsSync)
Check '后台同步已停止' (-not (Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue))
Compare-Snapshot '卸载我们的' $before (Snapshot stock)
Check '卸载后保留用户目录' (Test-Path "$env:LOCALAPPDATA\rime-windows\user\installation.yaml")

Write-Host '== 恢复为两个都安装'
Check '重新安装我们的' ((Run $Ours '/S') -eq 0); Start-Sleep 5
Check-Installed ours '我们的'
Check-Installed stock '原版'
Write-Host "结果：$script:failures 项失败"
exit $script:failures
