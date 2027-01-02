# 逐页截取设置窗口。在登录的桌面中运行，见 remote-desktop.sh。
param([switch]$Dark, [string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
$program = "$((Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows').WeaselRoot)\RimeWindowsSettings.exe"
$suffix = if ($Dark) { '-dark' } else { '' }
Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Stop-Process -Force
$previous = Set-Theme ([int](-not $Dark))
try {
  foreach ($page in 'input', 'candidates', 'appearance', 'sync', 'update', 'log') {
    # 已经打开时，第二次启动只切换页面。
    Start-Process $program $page
    Start-Sleep -Milliseconds $(if ($page -eq 'input') { 5000 } else { 1500 })
    $process = @(Get-Process RimeWindowsSettings | Where-Object { $_.MainWindowHandle -ne 0 })
    Check "只有一个窗口（$page）" ($process.Count -eq 1)
    $rect = New-Object Native+RECT
    [Native]::GetWindowRect($process[0].MainWindowHandle, [ref]$rect) | Out-Null
    $image = New-Object Drawing.Bitmap ($rect.right - $rect.left), ($rect.bottom - $rect.top)
    [Drawing.Graphics]::FromImage($image).CopyFromScreen($rect.left, $rect.top, 0, 0, $image.Size)
    $image.Save("$Captures\settings-$page$suffix.png")
  }
} finally {
  $null = Set-Theme $previous
  Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | ForEach-Object { $null = $_.CloseMainWindow() }
}
exit $script:failures
