# 逐页截取设置窗口，并检查标题栏的操作。在登录的桌面中运行，见 remote-desktop.sh。用 -Program 可查看刚编译、还没有安装的程序。
param([switch]$Dark, [string]$Captures = "$PSScriptRoot\..\captures", [string]$Program)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
$installed = "$((Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows').WeaselRoot)\RimeWindowsSettings.exe"
if (-not $Program) { $Program = $installed }
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Pointer {
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int x, y; }
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT point);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr window, uint flags);
  [DllImport("user32.dll")] static extern void mouse_event(uint flags, int x, int y, uint data, UIntPtr extra);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr window);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr window);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
  public static int Owner(IntPtr window) { uint id; GetWindowThreadProcessId(window, out id); return (int)id; }
  public static IntPtr At(int x, int y) { return GetAncestor(WindowFromPoint(new POINT { x = x, y = y }), 2); }
  public static void Button(bool up) { mouse_event(up ? 4u : 2u, 0, 0, 0, UIntPtr.Zero); }
}
'@
function Get-Rect { $rect = New-Object Native+RECT; [Native]::GetWindowRect($script:window, [ref]$rect) | Out-Null; $rect }
# 坐标是相对窗口左上角的界面像素，x 为负时从右边算起。光标下不是设置窗口时停止，避免点到桌面上其他程序。
function Point([int]$x, [int]$y) {
  $rect = Get-Rect; $scale = [Pointer]::GetDpiForWindow($script:window) / 96
  $point = [int]($(if ($x -lt 0) { $rect.right } else { $rect.left }) + $x * $scale), [int]($rect.top + $y * $scale)
  $other = [Pointer]::At($point[0], $point[1])
  if ($other -ne $script:window) { throw "($x, $y) 处不是设置窗口，而是 $((Get-Process -Id ([Pointer]::Owner($other))).ProcessName)，坐标 $point" }
  $point
}
function Click([int]$x, [int]$y, $count = 1) {
  $point = Point $x $y
  [Native]::Move($point[0], $point[1]); Start-Sleep -Milliseconds 150
  foreach ($i in 1..$count) { [Pointer]::Button($false); Start-Sleep -Milliseconds 30; [Pointer]::Button($true); Start-Sleep -Milliseconds 60 }
  Start-Sleep -Milliseconds 900
}
function Drag([int]$x, [int]$y, [int]$dx, [int]$dy) {
  $point = Point $x $y
  [Native]::Move($point[0], $point[1]); Start-Sleep -Milliseconds 200
  [Pointer]::Button($false)
  try { foreach ($i in 1..10) { Start-Sleep -Milliseconds 40; [Native]::Move([int]($point[0] + $dx * $i / 10), [int]($point[1] + $dy * $i / 10)) }; Start-Sleep -Milliseconds 150 } finally { [Pointer]::Button($true) }
  Start-Sleep -Milliseconds 500
}
function Save-Window($name) {
  $rect = Get-Rect
  $image = New-Object Drawing.Bitmap ($rect.right - $rect.left), ($rect.bottom - $rect.top)
  [Drawing.Graphics]::FromImage($image).CopyFromScreen($rect.left, $rect.top, 0, 0, $image.Size)
  $image.Save("$Captures\settings-$name$suffix.png")
}
$suffix = if ($Dark) { '-dark' } else { '' }
Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Stop-Process -Force
$previous = Set-Theme ([int](-not $Dark))
try {
  foreach ($page in 'input', 'candidates', 'plugins', 'appearance', 'sync', 'update', 'log', 'about') {
    # 已经打开时，第二次启动只切换页面。
    Start-Process $Program $page
    Start-Sleep -Milliseconds $(if ($page -eq 'input') { 5000 } else { 1500 })
    $process = @(Get-Process RimeWindowsSettings | Where-Object { $_.MainWindowHandle -ne 0 })
    Check "只有一个窗口（$page）" ($process.Count -eq 1)
    $script:window = $process[0].MainWindowHandle
    Save-Window $page
  }
  # 标题栏由界面绘制，移动、缩放和窗口按钮都要在真实窗口中检查。
  Start-Process $Program plugins; Start-Sleep -Milliseconds 1500
  Click 350 120
  Save-Window 'plugin'
  $before = Get-Rect; Drag 350 14 60 40; $after = Get-Rect
  Check '拖动顶部移动窗口' ($after.left - $before.left -gt 40 -and $after.top - $before.top -gt 20 -and $after.right - $after.left -eq $before.right - $before.left) "$($before.left),$($before.top) -> $($after.left),$($after.top)"
  $before = Get-Rect; Drag -3 300 60 0; $after = Get-Rect
  Check '拖动右边缘改变宽度' ($after.left -eq $before.left -and $after.right - $before.right -gt 40) "$($before.right) -> $($after.right)"
  $before = Get-Rect; Drag 350 2 0 -30; $after = Get-Rect
  Check '拖动上边缘改变高度' ($after.bottom -eq $before.bottom -and $before.top - $after.top -gt 20) "$($before.top) -> $($after.top)"
  Click 350 14 2
  Check '双击顶部最大化' ([Pointer]::IsZoomed($script:window))
  Save-Window 'maximised'
  Click -69 14
  Check '按钮还原窗口' (-not [Pointer]::IsZoomed($script:window))
  Click -115 14
  Check '按钮最小化窗口' ([Pointer]::IsIconic($script:window))
  [Pointer]::ShowWindow($script:window, 9) | Out-Null; Start-Sleep 1
  Click -69 14
  Check '按钮最大化窗口' ([Pointer]::IsZoomed($script:window))
  Click -2 2
  Start-Sleep 2
  Check '最大化时点击右上角关闭窗口' (-not (Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 }))
} finally {
  $null = Set-Theme $previous
  Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | ForEach-Object { $null = $_.CloseMainWindow() }
  # 界面会从自己的位置启动后台程序，换回已安装的。
  if ($Program -ne $installed) {
    Start-Sleep 2
    Get-Process RimeWindowsSettings -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Process $installed --background
  }
}
exit $script:failures
