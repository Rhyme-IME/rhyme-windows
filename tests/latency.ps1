# 测量从按键到候选窗出现的时间，与原版小狼毫对比，并检查合并词库后的第一次按键。需要两个输入法都已安装，在登录的桌面中运行。
param([int]$Count = 100, [string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
. "$PSScriptRoot\window.ps1"
. "$PSScriptRoot\service.ps1"
$panels = @{ ours = 'RimeWindowsPanel'; stock = 'WeaselPanel' }
function Measure-Key($name, $id) {
  if ([Native]::ForegroundProcess() -ne $script:target) { throw '测试窗口不在前台，已停止发送按键' }
  $value = [Desktop]::Measure($id, $panels[$name], 0x4E)
  Press 0x1B; Start-Sleep -Milliseconds 120
  $value
}
function Get-Percentile($values, $percent) { $sorted = @($values | Sort-Object); $sorted[[Math]::Min($sorted.Count - 1, [int][Math]::Ceiling($sorted.Count * $percent / 100) - 1)] }
$result = @{}
foreach ($name in 'stock', 'ours') {
  With-Target 64 $tips[$name] {
    param($id, $output)
    foreach ($i in 1..5) { $null = Measure-Key $name $id }
    $values = foreach ($i in 1..$Count) { Measure-Key $name $id }
    $missing = @($values | Where-Object { $_ -lt 0 }).Count
    $result[$name] = Get-Percentile $values 95
    Write-Host ("{0}：中位数 {1:N1} 毫秒，95% {2:N1} 毫秒，最长 {3:N1} 毫秒，没有出现 {4} 次" -f $(if ($name -eq 'ours') { '我们的' } else { '原版' }), (Get-Percentile $values 50), $result[$name], ($values | Measure-Object -Maximum).Maximum, $missing)
    Check "$name 每次都出现候选窗" ($missing -eq 0) $missing
  }
}
Check '95% 的按键不超过 30 毫秒' ($result.ours -le 30) $result.ours

Stop-Background; Save-State
try {
  Start-Server; $null = Connect-Server
  With-Target 64 $tips.ours {
    param($id, $output)
    $null = Measure-Key 'ours' $id
    $values = foreach ($i in 1..5) {
      $sync = Invoke-Task sync
      if ($sync.error) { throw $sync.error }
      Start-Sleep 1
      Measure-Key 'ours' $id
    }
    Write-Host ("合并后的第一次按键：{0} 毫秒" -f (($values | ForEach-Object { '{0:N1}' -f $_ }) -join '、'))
    Check '合并后的第一次按键不超过 80 毫秒' (($values | Measure-Object -Maximum).Maximum -le 80 -and ($values | Measure-Object -Minimum).Minimum -ge 0)
  }
} finally {
  if ($server -and -not $server.HasExited) { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue }
  Stop-Background; Restore-State
  Start-Process -Wait "$install\RimeWindowsDeployer.exe" '/deploy'
  Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
  Start-Process $program '--background'
}
Write-Host "结果：$script:failures 项失败"
exit $script:failures
