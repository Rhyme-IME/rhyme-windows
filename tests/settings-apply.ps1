# 在设置窗口中修改选项，再打字确认已经生效。在登录的桌面中运行，结束后恢复原来的配置。
param([string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type 'using System; using System.Runtime.InteropServices; public static class Settings { [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string n); [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr w, uint m, IntPtr a, IntPtr b); }'
# ID_WEASELTRAY_SETTINGS
$settingsCommand = [int](Select-String -Path "$PSScriptRoot\..\vendor\weasel\include\resource.h" -Pattern 'ID_WEASELTRAY_SETTINGS\s+(\d+)').Matches[0].Groups[1].Value
$install = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows').WeaselRoot
$program = "$install\RimeWindowsSettings.exe"
$user = "$env:LOCALAPPDATA\rime-windows\user"
$log = "$env:LOCALAPPDATA\rime-windows\logs\settings.log"
$backup = "$env:TEMP\rime-settings-backup"
$all = [Windows.Automation.Condition]::TrueCondition

function Find-Control($name, $type) {
  foreach ($i in 1..20) {
    $process = Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
    if ($process) {
      $window = [Windows.Automation.AutomationElement]::FromHandle($process.MainWindowHandle)
      $found = $window.FindAll('Descendants', $all) | Where-Object { $_.Current.Name -eq $name -and $_.Current.ControlType.ProgrammaticName -like "*$type" } | Select-Object -First 1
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
function Select-Item($name, $item) {
  (Find-Control $name 'ComboBox').GetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern).Expand()
  Start-Sleep -Milliseconds 400
  (Find-Control $item 'ListItem').GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
}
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

Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-Item -Recurse -Force $backup -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $backup | Out-Null
Copy-Item "$user\*.yaml" $backup
try {
  Open-Page 'input'; Start-Sleep 4
  $result = Wait-Deployed { Select-Item '拼音方案' '小鹤双拼' }
  Check '切换双拼后部署成功' ($result -match '部署完成') $result
  $text = Type-Once 'nihc' 'settings-flypy'
  Check '小鹤双拼 nihc 是你好' ($text -eq '你好') $text

  $null = Wait-Deployed { Select-Item '拼音方案' '全拼'; Switch-Toggle '按键纠错' }
  $text = Type-Once 'nihao'
  Check '换回全拼' ($text -eq '你好') $text
  Check '连续修改只部署一次' ((Get-Content $log -Encoding UTF8 | Select-Object -Last 2)[0] -match '已修改选项') ((Get-Content $log -Encoding UTF8 | Select-Object -Last 3) -join ' / ')

  Open-Page 'candidates'
  $null = Wait-Deployed { Select-Item '文字' '繁体'; Switch-Toggle '表情候选' }
  $text = Type-Once 'hanyu' 'settings-traditional'
  Check '繁体' ($text -eq '漢語') $text

  Open-Page 'appearance'
  $null = Wait-Deployed { Select-Item '排列' '竖排' }
  $null = Type-Once 'asdasd' 'settings-vertical'
  $null = Wait-Deployed { Select-Item '颜色' '深色' }
  $null = Type-Once 'asdasd' 'settings-vertical-dark'
  $null = Wait-Deployed { Select-Item '绘制方式' '小狼毫'; Select-Item '排列' '横排' }
  $null = Type-Once 'asdasd' 'settings-classic'
  $null = Wait-Deployed { (Find-Control '恢复默认' 'Button').GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }
  $null = Type-Once 'asdasd' 'settings-reset'

  $null = Wait-Deployed { 
    (Find-Control '字号' 'Slider').SetFocus(); Start-Sleep -Milliseconds 300
    $script:target = (Get-Process RimeWindowsSettings | Where-Object { $_.MainWindowHandle -ne 0 }).Id
    foreach ($i in 1..10) { Press 0x27 }
  }
  Check '用方向键调整字号' ((Get-Content "$user\weasel.custom.yaml" -Raw) -match 'style/font_point: 24')
  $null = Type-Once 'asdasd' 'settings-large'

  # 语言栏和托盘的“输入法设定”都由服务端处理。
  Get-Process RimeWindowsSettings | Stop-Process -Force
  Start-Sleep 1
  $server = [Settings]::FindWindow('RimeWindowsIPCWindow_1.0', [NullString]::Value)
  [Settings]::SendMessage($server, 0x111, [IntPtr]$settingsCommand, [IntPtr]::Zero) | Out-Null
  Start-Sleep 4
  Check '从输入法菜单打开' ([bool](Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 }))
  Open-Page 'appearance'

  # 关闭窗口时，还没有开始的部署要先完成。
  Switch-Toggle '显示切换提示'
  Start-Sleep -Milliseconds 200
  $null = (Get-Process RimeWindowsSettings | Where-Object { $_.MainWindowHandle -ne 0 }).CloseMainWindow()
  Start-Sleep 12
  $left = @(Get-CimInstance Win32_Process -Filter "Name='RimeWindowsSettings.exe'")
  Check '关闭后只留下后台同步' ($left.Count -eq 1 -and $left[0].CommandLine -like '*--background') ($left.CommandLine -join ' | ')
  Check '关闭前完成部署' ((Get-Content $log -Encoding UTF8 | Select-Object -Last 1) -match '部署完成') ((Get-Content $log -Encoding UTF8 | Select-Object -Last 1))
  Get-ChildItem "$user\*.custom.yaml" | ForEach-Object { Write-Host "--- $($_.Name)"; Get-Content $_ -Encoding UTF8 }
} finally {
  Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Stop-Process -Force
  Remove-Item "$user\*.custom.yaml"
  Copy-Item "$backup\*.yaml" $user -Force
  Start-Process -Wait "$install\RimeWindowsDeployer.exe" '/deploy'
  Start-Process $program '--background'
}
exit $script:failures
