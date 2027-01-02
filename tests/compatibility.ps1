# 在常见的程序中打字，没有安装的程序跳过。需要已安装，在登录的桌面中运行。
# 测试用管理员权限运行，普通权限的程序由资源管理器启动。
param([string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
. "$PSScriptRoot\window.ps1"
$work = "$env:TEMP\rime-compatibility"
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work | Out-Null

# 普通权限启动：资源管理器打开快捷方式时不继承管理员权限。
function Start-Normal($path, $arguments) {
  $link = "$work\$([guid]::NewGuid().ToString('N')).lnk"
  $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
  $shortcut.TargetPath = $path; $shortcut.Arguments = $arguments; $shortcut.Save()
  Start-Process explorer.exe "`"$link`""
}
function Test-Program($label, $title, [scriptblock]$start, [scriptblock]$read, $x = 400, $y = 400) {
  & $start
  $window = [IntPtr]::Zero
  foreach ($i in 1..60) { Start-Sleep -Milliseconds 250; $window = [Desktop]::FindTitle($title); if ($window -ne 0) { break } }
  if ($window -eq 0) { Check "$label 打开窗口" $false; return }
  $script:target = [Desktop]::ProcessOf($window)
  try {
    Start-Sleep 2
    [Desktop]::Place($window); Start-Sleep -Milliseconds 500
    [Native]::Click($x, $y); Start-Sleep -Milliseconds 500
    $null = [Desktop]::Activate($tips.ours[0], $tips.ours[1]); Start-Sleep 1
    if ([Console]::CapsLock) { Press 0x14 }
    Type-Letters 'nihao'; Start-Sleep -Milliseconds 900
    Capture "compatibility-$title"
    Press 0x20; Start-Sleep -Milliseconds 500
    Type-Letters 'shijie'; Start-Sleep -Milliseconds 500; Press 0x20; Start-Sleep -Milliseconds 800
    $text = & $read $window
    Check "$label 输入中文" ($text -like '*你好世界*') "[$text]"
  } catch { Check "$label 输入中文" $false $_ } finally { Stop-Process -Id $script:target -Force -ErrorAction SilentlyContinue; Start-Sleep 1 }
}
function New-Text($name) { $path = "$work\$name.txt"; Set-Content $path ''; $path }

try {
  Test-Program '记事本' 'rime-notepad' { Start-Normal "$env:WINDIR\System32\notepad.exe" (New-Text 'rime-notepad') } { param($window) [Desktop]::EditText($window) }
  Test-Program '管理员权限的记事本' 'rime-admin' { Start-Process "$env:WINDIR\System32\notepad.exe" (New-Text 'rime-admin') } { param($window) [Desktop]::EditText($window) }
  Test-Program '32 位的记事本' 'rime-wow64' { Start-Process "$env:WINDIR\SysWOW64\notepad.exe" (New-Text 'rime-wow64') } { param($window) [Desktop]::EditText($window) }
  [IO.File]::WriteAllText("$work\console.ps1", "`$Host.UI.RawUI.WindowTitle = 'rime-console'; [IO.File]::WriteAllText('$work\console.txt', (Read-Host))", (New-Object Text.UTF8Encoding $true))
  # 点标题栏：点击内容会进入选择状态，暂停输出。
  Test-Program '控制台' 'rime-console' { Start-Normal "$env:WINDIR\System32\conhost.exe" "powershell.exe -NoProfile -ExecutionPolicy Bypass -File $work\console.ps1" } { Press 0x0D; Start-Sleep 1; [IO.File]::ReadAllText("$work\console.txt") } 600 165
  [IO.File]::WriteAllText("$work\page.html", '<!doctype html><meta charset="utf-8"><title>rime-web</title><textarea autofocus style="position:fixed;inset:0;width:100%;height:100%;font-size:20px" oninput="document.title=''rime-web ''+this.value"></textarea>', (New-Object Text.UTF8Encoding $true))
  $page = ([Uri]"$work\page.html").AbsoluteUri
  foreach ($browser in @('Edge', "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"), @('Chrome', "$env:ProgramFiles\Google\Chrome\Application\chrome.exe")) {
    if (-not (Test-Path $browser[1])) { Write-Host "跳过  没有安装 $($browser[0])"; continue }
    Test-Program $browser[0] 'rime-web' { Start-Normal $browser[1] "--user-data-dir=`"$work\$($browser[0])`" --no-first-run --no-default-browser-check --new-window $page" } { param($window) [Desktop]::Title($window) }
  }
  $firefox = "$env:ProgramFiles\Mozilla Firefox\firefox.exe"
  if (Test-Path $firefox) {
    New-Item -ItemType Directory -Force "$work\Firefox" | Out-Null
    Test-Program 'Firefox' 'rime-web' { Start-Normal $firefox "-no-remote -profile `"$work\Firefox`" $page" } { param($window) [Desktop]::Title($window) }
  } else { Write-Host '跳过  没有安装 Firefox' }
  foreach ($name in 'Word', 'Windows 终端') { Write-Host "跳过  $name 需要手动测试" }
} finally {
  Start-Sleep 1
  Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
Write-Host "结果：$script:failures 项失败"
exit $script:failures
