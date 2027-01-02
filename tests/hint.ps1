# 检查中英提示：切换时都要出现，并且在光标旁边。需要已安装，在登录的桌面中运行。
param([string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
. "$PSScriptRoot\window.ps1"
Add-Type @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;
public static class Hint {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int left, top, right, bottom; }
  [StructLayout(LayoutKind.Sequential)] struct INFO { public int size, flags; public IntPtr active, focus, capture, menu, move, caret; public RECT rect; }
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int x, y; }
  [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint thread, ref INFO info);
  [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr window, ref POINT point);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr window, out RECT rect);
  // 前台窗口的光标，返回左侧和下边缘在屏幕上的位置。
  public static int[] Caret() {
    var info = new INFO(); info.size = Marshal.SizeOf(typeof(INFO));
    if (!GetGUIThreadInfo(0, ref info) || info.caret == IntPtr.Zero) return null;
    var point = new POINT { x = info.rect.left, y = info.rect.bottom };
    ClientToScreen(info.caret, ref point);
    return new[] { point.x, point.y };
  }
  public static int[] Position(IntPtr window) { RECT rect; GetWindowRect(window, out rect); return new[] { rect.left, rect.top }; }
}
'@
$server = (Get-Process RimeWindowsServer).Id
# 等待提示出现并停稳，返回左上角，没有出现时为空。
function Wait-Hint($timeout) {
  $timer = [Diagnostics.Stopwatch]::StartNew()
  while ($timer.ElapsedMilliseconds -lt $timeout) {
    if ([Desktop]::FindPanel($server, 'RimeWindowsPanel') -ne 0) {
      Start-Sleep -Milliseconds 150
      $window = [Desktop]::FindPanel($server, 'RimeWindowsPanel')
      if ($window -ne 0) { return [Hint]::Position($window) }
    }
    Start-Sleep -Milliseconds 5
  }
}
function Wait-Gone { foreach ($i in 1..40) { if ([Desktop]::FindPanel($server, 'RimeWindowsPanel') -eq 0) { return }; Start-Sleep -Milliseconds 100 }; throw '提示没有消失' }
function Check-Hint($name, $key, $picture) {
  Wait-Gone
  $caret = [Hint]::Caret()
  Press $key
  $hint = Wait-Hint 1000
  if ($picture) { Capture $picture }
  if (-not $hint) { Check $name $false '没有出现'; return }
  # 提示在光标下方，靠近屏幕下边缘时在上方。没有系统光标的程序只检查是否出现。
  $near = -not $caret -or ([Math]::Abs($hint[0] - $caret[0]) -le 40 -and [Math]::Abs($hint[1] - $caret[1]) -le 60)
  Check $name $near "光标 $caret，提示 $hint"
}
foreach ($bits in 64, 32) {
  With-Target $bits $tips.ours {
    param($id, $output)
    Type-Letters 'nihao'; Press 0x20; Start-Sleep -Milliseconds 300
    Check-Hint "$bits 位 Shift 切换英文" 0xA0
    Type-Letters 'the quick brown fox jumps'; Press 0x0D; Type-Letters 'over the lazy dog'
    Check-Hint "$bits 位 输入英文后切换中文" 0xA0 "hint-shift-$bits"
    Check-Hint "$bits 位 打开大写锁定" 0x14 "hint-caps-$bits"
    Start-Sleep -Milliseconds 300; Capture "taskbar-caps-$bits"
    Check-Hint "$bits 位 大写锁定打开时按 Shift" 0xA0 "hint-caps-shift-$bits"
    Wait-Gone; [Native]::Key(0xA0, $false); Press 0x08; [Native]::Key(0xA0, $true)
    Check "$bits 位 Shift 加其他按键时不提示" (-not (Wait-Hint 700))
    Type-Letters 'g'
    Start-Sleep -Milliseconds 200
    Type-Letters 'abc'
    Check-Hint "$bits 位 关闭大写锁定" 0x14 "hint-caps-off-$bits"
    Start-Sleep -Milliseconds 500; Capture "taskbar-normal-$bits"
    $text = Read-Text $output
    Check "$bits 位 大写锁定输入大写" ($text -clike '*GABC') "[$text]"
    Press 0xA0; Wait-Gone
    Check-Hint "$bits 位 英文状态打开大写锁定" 0x14
    Check-Hint "$bits 位 英文状态关闭大写锁定" 0x14
    Press 0xA0; Wait-Gone
    # 打字时切换大写锁定，不能清空拼音。
    Type-Letters 'nihao'; Press 0x14; Start-Sleep -Milliseconds 700; Press 0x14; Start-Sleep -Milliseconds 700; Press 0x20
    $text = Read-Text $output
    Check "$bits 位 切换大写锁定后拼音还在" ($text -like '*你好') "[$text]"
    # RustDesk 在每个按键前后各按一次大写锁定，不能每次都提示。
    Wait-Gone; Press 0x14; $null = Wait-Hint 800; Type-Wrapped 'a'; Press-Wrapped 0x1B; Start-Sleep 2; Wait-Gone
    $shown = 0
    foreach ($c in 'nihao'.ToUpper().ToCharArray()) { Press-Wrapped ([uint16][char]$c); if ([Desktop]::FindPanel($server, 'RimeWindowsPanel') -ne 0) { $shown++ } }
    if (Wait-Hint 900) { $shown++ }
    Press-Wrapped 0x20
    if (Wait-Hint 900) { $shown++ }
    $text = Read-Text $output
    Check "$bits 位 RustDesk 打字时不提示" ($shown -eq 0 -and $text -like '*你好你好') "$shown 次 [$text]"
    Start-Sleep -Milliseconds 500; Capture "taskbar-rustdesk-$bits"
    Press 0x14; Start-Sleep 1
  }
}
# 在一个窗口打字后，到另一个窗口切换。
With-Target 64 $tips.ours {
  param($first)
  With-Target 32 $tips.ours {
    param($second)
    Type-Letters 'shijie'; Press 0x20
    $script:target = $first
    [Native]::Click(400, 190); Start-Sleep -Milliseconds 600
    Check-Hint '换到另一个窗口后切换' 0xA0 'hint-window'
    Press 0xA0
  } 520
} 120
Write-Host "结果：$script:failures 项失败"
exit $script:failures
