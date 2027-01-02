# 验证安装位置：更换、升级时保留、拒绝有其他文件的文件夹；升级、更换位置和卸载时只删除文件表中的文件。结束后装回默认位置。
# 会改动系统，只在开发虚拟机上运行，在登录的桌面中运行。
param([Parameter(Mandatory)][string]$Ours, [string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$Ours = (Resolve-Path $Ours).Path
$default = "$env:ProgramFiles\rime-windows"
$base = "$env:SystemDrive\韵 安装测试"
$first = "$base\第一处"
$second = "$base\second"
$used = "$base\used"

function Run($path, $arguments) {
  # /D= 必须在最后，不能加引号。不用 Start-Process：它会在参数末尾加空格。
  $process = [Diagnostics.Process]::Start($path, $arguments)
  if (-not $process.WaitForExit(240000)) { throw "超时：$path" }
  $process.ExitCode
}
function Get-Root { (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows' -ErrorAction SilentlyContinue).WeaselRoot }
function Check-Location($label, $directory) {
  Start-Sleep 5
  $run = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run').RimeWindowsServer
  $uninstall = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\rime-windows').UninstallString
  $link = (New-Object -ComObject WScript.Shell).CreateShortcut("$env:ProgramData\Microsoft\Windows\Start Menu\Programs\韵设置.lnk").TargetPath
  $server = (Get-Process RimeWindowsServer -ErrorAction SilentlyContinue).Path
  Check "$label：注册的位置" ((Get-Root) -eq $directory) (Get-Root)
  Check "$label：启动项" ($run -eq "`"$directory\RimeWindowsServer.exe`"") $run
  Check "$label：卸载项" ($uninstall -eq "`"$directory\uninstall.exe`"") $uninstall
  Check "$label：开始菜单" ($link -eq "$directory\RimeWindowsSettings.exe") $link
  Check "$label：正在运行的服务" ($server -eq "$directory\RimeWindowsServer.exe") "$server"
}
function Check-Typing($label) {
  With-Target 64 $tips.ours {
    param($id, $output)
    Type-Letters 'nihao'; Start-Sleep -Milliseconds 700; Press 0x20
    $text = Read-Text $output
    Check "$label：打字" ($text -eq '你好') "[$text]"
  }
}
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class Dialog {
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr w, uint m, IntPtr a, IntPtr b);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr w, uint m, IntPtr a, string b);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr w, uint m, IntPtr a, StringBuilder b);
  // 提示框打开时，同步的点击会一直等待。
  public static void Click(IntPtr w) { PostMessage(w, 0xF5, IntPtr.Zero, IntPtr.Zero); }
  [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr w);
  [DllImport("user32.dll")] public static extern IntPtr GetLastActivePopup(IntPtr w);
  [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr w, int id);
  public static void SetText(IntPtr w, string text) { SendMessage(w, 0xC, IntPtr.Zero, text); }
  public static string GetText(IntPtr w) { var text = new StringBuilder(1024); SendMessage(w, 0xD, (IntPtr)text.Capacity, text); return text.ToString(); }
}
'@
# 安装窗口中的控件，按窗口类和编号查找。Button 1 是“下一步”，Edit 1019 是安装位置。
function Find-Control($process, $class, $id) {
  $automation = [Windows.Automation.AutomationElement]
  $condition = New-Object Windows.Automation.AndCondition (New-Object Windows.Automation.PropertyCondition $automation::AutomationIdProperty, $id), (New-Object Windows.Automation.PropertyCondition $automation::ClassNameProperty, $class)
  foreach ($i in 1..40) {
    $process.Refresh()
    if ($process.MainWindowHandle -ne [IntPtr]::Zero) {
      $control = $automation::FromHandle($process.MainWindowHandle).FindFirst('Descendants', $condition)
      if ($control) { return [IntPtr]$control.Current.NativeWindowHandle }
    }
    Start-Sleep -Milliseconds 250
  }
  throw "没有找到控件 $class $id"
}

function Install($label, $directory) { Check $label ((Run $Ours "/S /D=$directory") -eq 0 -and (Get-Root) -eq $directory) (Get-Root); Start-Sleep 5 }
# 卸载程序会复制自己再运行，原进程立即结束，所以等到安装位置中的卸载程序消失。
function Uninstall($label, $directory) {
  Run "$directory\uninstall.exe" '/S' | Out-Null
  foreach ($i in 1..60) { Start-Sleep 1; if (-not (Test-Path "$directory\uninstall.exe")) { break } }
  Start-Sleep 2
  Check $label (-not (Test-Path "$directory\uninstall.exe") -and -not (Get-Root)) (Get-Root)
}
function Get-Files($directory) { @(Get-ChildItem $directory -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($directory.Length + 1) } | Sort-Object) }
# 用户放进安装位置的文件，包括与自带文件相似的名称。
$mine = 'mine.txt', 'my.dll', 'data\mine.txt', 'data\default.yaml.bak', 'data\lua\mine.lua', 'data\lua\wanxiang\mine.lua', 'data\我的词库\词 库.txt' | Sort-Object
function Add-Mine($directory) {
  foreach ($name in $mine) { New-Item -ItemType Directory -Force (Split-Path "$directory\$name") | Out-Null; Set-Content -LiteralPath "$directory\$name" "mine $name" -Encoding UTF8 }
  New-Item -ItemType Directory -Force "$directory\data\空文件夹" | Out-Null
}
function Check-Mine($label, $directory, $installed) {
  $changed = $mine | Where-Object { -not (Test-Path -LiteralPath "$directory\$_") -or (Get-Content -LiteralPath "$directory\$_" -Encoding UTF8) -ne "mine $_" }
  Check "${label}：用户的文件没有变化" (-not $changed -and (Test-Path "$directory\data\空文件夹")) ($changed -join ',')
  $expected = @(@($mine) + @($installed) | Where-Object { $_ } | Sort-Object)
  $difference = Compare-Object $expected (Get-Files $directory)
  Check "${label}：没有多余或缺少的文件" (-not $difference) (($difference | ForEach-Object { "$($_.SideIndicator)$($_.InputObject)" }) -join ',')
}

try {
  New-Item -ItemType Directory -Force "$used\data" | Out-Null
  Set-Content "$used\mine.txt" 'mine'; Set-Content "$used\data\mine.txt" 'mine'

  Write-Host '== 更换位置'
  Check '安装到第一处' ((Run $Ours "/S /D=$first") -eq 0)
  Check-Location '第一处' $first
  Check '默认位置已删除' (-not (Test-Path $default)) "剩余：$((Get-Files $default) -join ',')"
  Check-Typing '第一处'
  Check '安装到第二处' ((Run $Ours "/S /D=$second") -eq 0)
  Check-Location '第二处' $second
  Check '第一处已删除' (-not (Test-Path $first))

  # 删除时文件和文件夹仍被占用，稍后才释放。
  $hold = { param($directory)
    $file = [IO.File]::Open("$directory\data\default.yaml", 'Open', 'Read', 'None')
    Set-Content "$env:TEMP\rime-hold" ''
    while (Test-Path "$directory\weasel.dll") { Start-Sleep -Milliseconds 50 }
    Start-Sleep 1; $file.Close()
    while (Test-Path "$directory\data") { Start-Sleep -Milliseconds 50 }
    Start-Sleep 1 }
  Remove-Item "$env:TEMP\rime-hold" -ErrorAction SilentlyContinue
  $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes("& { $hold } '$second'"))
  $holder = Start-Process -PassThru powershell.exe "-NoProfile -EncodedCommand $encoded" -WorkingDirectory $second -WindowStyle Hidden
  foreach ($i in 1..40) { if (Test-Path "$env:TEMP\rime-hold") { break }; Start-Sleep -Milliseconds 250 }
  Check '文件已被占用' ((Test-Path "$env:TEMP\rime-hold") -and -not $holder.HasExited)
  Check '占用时更换位置' ((Run $Ours "/S /D=$first") -eq 0)
  Check '释放后删除干净' (-not (Test-Path $second)) "剩余：$((Get-Files $second) -join ',')"
  Stop-Process -Id $holder.Id -Force -ErrorAction SilentlyContinue
  Remove-Item "$env:TEMP\rime-hold" -ErrorAction SilentlyContinue
  Check '换回第二处' ((Run $Ours "/S /D=$second") -eq 0); Start-Sleep 5

  Write-Host '== 升级时保留位置'
  Check '不指定位置' ((Run $Ours '/S') -eq 0)
  Check-Location '升级后' $second
  Check '没有装到默认位置' (-not (Test-Path $default))

  Write-Host '== 同一位置的不同写法'
  Check '末尾带反斜杠' ((Run $Ours "/S /D=$second\") -eq 0)
  Check-Location '末尾带反斜杠' $second
  cmd /c mklink /J "$base\link" $second | Out-Null
  Check '经过目录联接' ((Run $Ours "/S /D=$base\link") -eq 0)
  Check-Location '经过目录联接' "$base\link"
  Check '没有删除刚安装的文件' (Test-Path "$second\data\default.yaml")
  Check '改回原来的写法' ((Run $Ours "/S /D=$second") -eq 0)
  cmd /c rmdir "$base\link"
  Check-Location '改回原来的写法' $second

  Write-Host '== 不能使用的位置'
  $code = Run $Ours "/S /D=$second\data\inner"
  Check '拒绝原位置的 data' ($code -eq 4) $code
  # NSIS 会忽略无效的 /D=。
  Check '磁盘不存在时沿用原来的位置' ((Run $Ours '/S /D=Q:\rime-windows') -eq 0 -and (Get-Root) -eq $second) (Get-Root)
  Start-Sleep 5
  $code = Run $Ours "/S /D=$used"
  Check '静默安装拒绝' ($code -eq 4) $code
  Check '其他文件没有变化' ((Test-Path "$used\mine.txt") -and (Test-Path "$used\data\mine.txt") -and (Get-ChildItem $used -Recurse -File).Count -eq 2)
  Check '仍使用原来的位置' ((Get-Root) -eq $second -and (Get-Process RimeWindowsServer).Path -eq "$second\RimeWindowsServer.exe")

  Write-Host '== 选择页面'
  $process = [Diagnostics.Process]::Start($Ours)
  try {
    Start-Sleep 2
    [Dialog]::Click((Find-Control $process 'Button' '1'))
    $edit = Find-Control $process 'Edit' '1019'
    $value = [Dialog]::GetText($edit)
    Check '默认显示已安装的位置' ($value -eq $second) $value
    Start-Sleep -Milliseconds 500; Capture 'install-location'
    [Dialog]::SetText($edit, "$env:SystemDrive\"); Start-Sleep 1
    Check '不能装到根目录' (-not [Dialog]::IsWindowEnabled((Find-Control $process 'Button' '1')))
    [Dialog]::SetText($edit, $used)
    [Dialog]::Click((Find-Control $process 'Button' '1'))
    Start-Sleep 2; Capture 'install-location-used'
    $popup = [Dialog]::GetLastActivePopup($process.MainWindowHandle)
    $message = [Dialog]::GetText([Dialog]::GetDlgItem($popup, 0xFFFF))
    Check '提示改用子文件夹' ($message -like "*$used\rime-windows") $message
    [Dialog]::Click([Dialog]::GetDlgItem($popup, 2)); Start-Sleep 1
    $value = [Dialog]::GetText((Find-Control $process 'Edit' '1019'))
    Check '取消后留在选择页面' ($value -eq $used) $value
    [Dialog]::Click((Find-Control $process 'Button' '1')); Start-Sleep 1
    $popup = [Dialog]::GetLastActivePopup($process.MainWindowHandle)
    [Dialog]::Click([Dialog]::GetDlgItem($popup, 1))
    foreach ($i in 1..120) { Start-Sleep 1; if ((Get-Process RimeWindowsServer -ErrorAction SilentlyContinue).Path -like "$used\*") { break } }
    Check-Location '从页面安装' "$used\rime-windows"
    Check '第二处已删除' (-not (Test-Path $second))
    Check '其他文件仍在' ((Test-Path "$used\mine.txt") -and (Test-Path "$used\data\mine.txt"))
  } finally { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue }

  Write-Host '== 只删除文件表中的文件'
  $third = "$used\rime-windows"
  $table = [IO.File]::ReadAllLines("$third\files.txt", [Text.Encoding]::Unicode)
  $installed = @($table | Where-Object { $_ -notlike '*\' }) + 'files.txt'
  $difference = Compare-Object ($installed | Sort-Object) (Get-Files $third)
  Check '文件表与安装的文件一致' ($installed.Count -gt 50 -and -not $difference) "$($installed.Count) $($difference.InputObject -join ',')"

  Add-Mine $third
  Set-Content "$third\data\old.txt" 'old'; Set-Content "$used\outside.txt" 'outside'
  # 上一个版本的文件，以及不应该被执行的内容。
  $extra = 'data\old.txt', '..\outside.txt', 'data\..\..\outside.txt', "$used\outside.txt", 'data\*.bak', 'data\mine.tx?', '', 'data\lua\'
  [IO.File]::WriteAllLines("$third\files.txt", [string[]]($table + $extra), (New-Object Text.UnicodeEncoding $false, $false))
  Install '升级' $third
  Check-Mine '升级' $third $installed
  Check '升级：安装位置以外的文件没有变化' ((Get-Content "$used\outside.txt") -eq 'outside')

  Install '更换位置' $first
  Check-Mine '更换位置' $third
  Add-Mine $first
  # 最早的版本没有文件表。
  Remove-Item "$first\files.txt"
  Install '从没有文件表的版本更换位置' $second
  Check-Mine '从没有文件表的版本更换位置' $first

  Add-Mine $second
  # 卸载不依赖安装位置中的文件表。
  [IO.File]::WriteAllLines("$second\files.txt", [string[]]$mine, (New-Object Text.UnicodeEncoding $false, $false))
  Uninstall '卸载' $second
  Check-Mine '卸载' $second
  Remove-Item -Recurse -Force $second
  Install '重新安装' $second
  Uninstall '没有其他文件时卸载' $second
  Check '没有其他文件时删除整个文件夹' (-not (Test-Path $second)) ((Get-Files $second) -join ',')
} finally {
  Write-Host '== 恢复到默认位置'
  Check '安装到默认位置' ((Run $Ours "/S /D=$default") -eq 0)
  Check-Location '默认位置' $default
  Remove-Item -Recurse -Force $base -ErrorAction SilentlyContinue
}
Check-Typing '默认位置'
Write-Host "结果：$script:failures 项失败"
exit $script:failures
