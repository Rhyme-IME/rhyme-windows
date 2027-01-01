# 截取候选窗和中英提示，用来对照微软拼音。Name 是 desktop.ps1 中的输入法名称。
param([string]$Name = 'ours', [string]$Captures = "$PSScriptRoot\..\captures", [switch]$Dark)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
$prefix = if ($Dark) { "$Name-dark" } else { $Name }
# 微软拼音会沿用上次的中英文状态。字母直接进入文本框，说明是英文。
function Use-Chinese($output) {
  Type-Letters 'a'
  Start-Sleep -Milliseconds 300
  Press 0x1B
  if (Read-Text $output) { Press 0xA0; Press 0x08; Start-Sleep -Milliseconds 1500 }
}
function Show-Candidates($letters, $name) { Type-Letters $letters; Start-Sleep -Milliseconds 1000; Capture "$prefix-$name" }
$previous = Set-Theme ([int](-not $Dark))
try {
  With-Target 64 $tips[$Name] {
    param($id, $output)
    [Native]::Move(1000, 700)
    Use-Chinese $output
    Show-Candidates 'asdasd' 'first'
    Press 0x22; Start-Sleep -Milliseconds 600; Capture "$prefix-second"
    # 第二个候选和翻页箭头的悬停效果。
    [Native]::Move(310, 278); Start-Sleep -Milliseconds 500; Capture "$prefix-hover"
    # 点左箭头回到第一页。
    if ($Name -eq 'ours') { [Native]::Click(700, 278); Start-Sleep -Milliseconds 600; Capture "$prefix-previous" }
    [Native]::Move(1000, 700)
    Press 0x1B
    Show-Candidates 'a' 'single'; Press 0x1B
    Start-Sleep -Milliseconds 400
    # 提示出现的时间不固定，多截几张。
    foreach ($mode in 'en', 'zh') {
      Press 0xA0
      foreach ($i in 1..3) { Start-Sleep -Milliseconds 120; Capture "$prefix-$mode$i" }
      Start-Sleep -Milliseconds 1500
    }
  } 200 $(if ($Dark) { 'Black' } else { 'White' })
  if (-not $Dark) {
    With-Target 64 $tips[$Name] {
      param($id, $output)
      Use-Chinese $output
      Show-Candidates 'asdasd' 'bottom'; Press 0x1B
    } 690
    # 系统是浅色、编辑区是深色时，提示要跟随编辑区。
    With-Target 64 $tips[$Name] {
      param($id, $output)
      Use-Chinese $output
      [Native]::Move(1000, 700)
      foreach ($mode in 'en', 'zh') {
        Press 0xA0; Start-Sleep -Milliseconds 300; Capture "$prefix-black-$mode"; Start-Sleep -Milliseconds 1500
      }
    } 200 'Black'
  }
} finally { $null = Set-Theme $previous }
exit $script:failures
