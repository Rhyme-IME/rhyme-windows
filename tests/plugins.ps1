# 在设置窗口中打开智能英文插件，再打字确认已经生效。在登录的桌面中运行，结束后恢复原来的配置。
param([string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$install = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows').WeaselRoot
$program = "$install\RimeWindowsSettings.exe"
$user = "$env:LOCALAPPDATA\rime-windows\user"
$log = "$env:LOCALAPPDATA\rime-windows\logs\settings.log"
$backup = "$env:TEMP\rime-plugins-backup"
$all = [Windows.Automation.Condition]::TrueCondition

function Find-Control($name, $type) {
  foreach ($i in 1..20) {
    $process = Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
    if ($process) {
      $window = [Windows.Automation.AutomationElement]::FromHandle($process.MainWindowHandle)
      $found = $window.FindAll('Descendants', $all) | Where-Object { $_.Current.Name -like $name -and $_.Current.ControlType.ProgrammaticName -like "*$type" } | Select-Object -First 1
      if ($found) { return $found }
    }
    Start-Sleep -Milliseconds 300
  }
  throw "没有找到控件：$name"
}
function Open-Page($page) { Start-Process $program $page; Start-Sleep -Milliseconds 1200 }
# 操作后等待部署完成。
function Wait-Deployed([scriptblock]$action) {
  $before = @(Select-String '部署完成|部署失败' $log -Encoding UTF8 -ErrorAction SilentlyContinue).Count
  & $action
  foreach ($i in 1..120) {
    Start-Sleep -Milliseconds 500
    $lines = @(Select-String '部署完成|部署失败' $log -Encoding UTF8 -ErrorAction SilentlyContinue)
    if ($lines.Count -gt $before) { Start-Sleep 1; return $lines[-1].Line }
  }
  throw '没有等到部署'
}
function Switch-Toggle($name) { (Find-Control $name 'Button').GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Toggle() }
# 开关在插件的二级页面中。列表里的按钮名称还包含版本和状态。
function Open-Plugin { Open-Page 'plugins'; (Find-Control '智能英文*' 'Button').GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke(); Start-Sleep -Milliseconds 800 }
function Type-Once($letters, $name, $background = 'White') {
  $script:typed = $null
  With-Target 64 $tips.ours {
    param($id, $output)
    Type-Letters $letters; Start-Sleep -Milliseconds 900
    if ($name) { Capture $name }
    Press 0x20
    $script:typed = Read-Text $output
  } 200 $background
  $script:typed
}

foreach ($file in 'data\plugins\smart_english\plugin.json', 'data\lua\smart_english.lua', 'data\lua\smart_english_pinyin.lua') {
  Check "已安装 $file" (Test-Path "$install\$file")
}
Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-Item -Recurse -Force $backup -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $backup | Out-Null
Copy-Item "$user\*.yaml" $backup
try {
  Open-Page 'plugins'; Start-Sleep 4; Open-Plugin
  $result = Wait-Deployed { Switch-Toggle '启用插件' }
  Check '打开插件后部署成功' ($result -match '部署完成') $result
  foreach ($case in @('windows', 'Windows'), @('github', 'GitHub'), @('women', '我们'), @('shi', '是')) {
    $text = Type-Once $case[0] "plugin-$($case[0])"
    Check "$($case[0]) 是 $($case[1])" ($text -ceq $case[1]) "[$text]"
  }
  Open-Plugin
  $result = Wait-Deployed { Switch-Toggle '启用插件' }
  Check '关闭插件后部署成功' ($result -match '部署完成') $result
  $custom = Get-Content "$user\wanxiang.custom.yaml" -Raw -Encoding UTF8
  Check '关闭后写入停用' ($custom -match 'smart_english/enabled: false') $custom
  $text = Type-Once 'nihao'
  Check '关闭后中文正常' ($text -eq '你好') "[$text]"
} finally {
  Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Stop-Process -Force
  Remove-Item "$user\*.custom.yaml"
  Copy-Item "$backup\*.yaml" $user -Force
  Start-Process -Wait "$install\RimeWindowsDeployer.exe" '/deploy'
}
Write-Host "结果：$script:failures 项失败"
exit $script:failures
