# 打字和截图的公共函数，由其他测试引入。截图写入 $Captures。
New-Item -ItemType Directory -Force $Captures | Out-Null
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Native {
  [StructLayout(LayoutKind.Sequential)] struct MOUSE { public int x, y; public uint data, flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] struct KEY { public ushort vk, scan; public uint flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Explicit)] struct DATA { [FieldOffset(0)] public MOUSE mouse; [FieldOffset(0)] public KEY key; }
  [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public DATA data; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int left, top, right, bottom; }
  [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint count, INPUT[] inputs, int size);
  [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out RECT rect);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
  public static uint ForegroundProcess() { uint id; GetWindowThreadProcessId(GetForegroundWindow(), out id); return id; }
  public static void Key(ushort vk, bool up) {
    var input = new INPUT { type = 1 };
    input.data.key = new KEY { vk = vk, scan = (ushort)MapVirtualKey(vk, 0), flags = up ? 2u : 0u };
    if (SendInput(1, new[] { input }, Marshal.SizeOf(typeof(INPUT))) != 1) throw new Exception("SendInput 失败：" + Marshal.GetLastWin32Error());
  }
  // SetCursorPos 不产生移动消息，要再发一次真实的移动才有悬停效果。
  public static void Move(int x, int y) {
    SetCursorPos(x, y);
    foreach (int step in new[] { 1, -1 }) {
      var input = new INPUT { type = 0 };
      input.data.mouse = new MOUSE { x = step, flags = 1 };
      SendInput(1, new[] { input }, Marshal.SizeOf(typeof(INPUT)));
    }
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr w, string l, uint flags, uint timeout, out IntPtr result);
  public static void NotifyTheme() { IntPtr result; SendMessageTimeout((IntPtr)0xffff, 0x1A, IntPtr.Zero, "ImmersiveColorSet", 2, 1000, out result); }
  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    foreach (uint flag in new uint[] { 2, 4 }) {
      var input = new INPUT { type = 0 };
      input.data.mouse = new MOUSE { flags = flag };
      SendInput(1, new[] { input }, Marshal.SizeOf(typeof(INPUT)));
    }
  }
}
'@
[Native]::SetProcessDPIAware() | Out-Null
$script:failures = 0
function Check($name, $condition, $detail = '') {
  if ($condition) { Write-Host "通过  $name" } else { $script:failures++; Write-Host "失败  $name  $detail" }
}
# 每次按键前都确认前台是测试窗口，否则会打进桌面上其他程序。
function Press($vk) {
  if ([Native]::ForegroundProcess() -ne $script:target) { throw '测试窗口不在前台，已停止发送按键' }
  [Native]::Key($vk, $false); Start-Sleep -Milliseconds 25; [Native]::Key($vk, $true); Start-Sleep -Milliseconds 45
}
function Press-Wrapped($vk) { Press 0x14; Press $vk; Press 0x14 }
function Type-Wrapped($text) { foreach ($c in $text.ToUpper().ToCharArray()) { Press-Wrapped ([uint16][char]$c) } }
function Type-Letters($text) { foreach ($c in $text.ToUpper().ToCharArray()) { Press ([uint16][char]$c) } }
function Capture($name) {
  $bounds = [Windows.Forms.SystemInformation]::VirtualScreen
  $image = New-Object Drawing.Bitmap $bounds.Width, $bounds.Height
  [Drawing.Graphics]::FromImage($image).CopyFromScreen($bounds.Location, [Drawing.Point]::Empty, $bounds.Size)
  $image.Save("$Captures\$name.png")
}
function With-Target($bits, $ids, $action, $y = 200, $background = 'White') {
  $shell = if ($bits -eq 32) { "$env:WINDIR\SysWOW64\WindowsPowerShell\v1.0\powershell.exe" } else { "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" }
  $output = "$env:TEMP\rime-typing-$bits.txt"
  Remove-Item $output, "$output.error" -ErrorAction SilentlyContinue
  # 不能用 -WindowStyle Hidden 隐藏控制台，测试窗口也会被一起隐藏。
  $start = New-Object Diagnostics.ProcessStartInfo $shell, "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\target.ps1`" -Output `"$output`" -Clsid $($ids[0]) -Profile $($ids[1]) -Y $y -Background $background" -Property @{ UseShellExecute = $false; CreateNoWindow = $true }
  $process = [Diagnostics.Process]::Start($start)
  $script:target = $process.Id
  try {
    foreach ($i in 1..60) { Start-Sleep -Milliseconds 250; if (Test-Path $output) { break } }
    Start-Sleep 1
    # 后台进程启动的窗口不一定在最前面，点一下才有输入焦点。
    [Native]::Click(400, $y + 50)
    Start-Sleep -Milliseconds 800
    if (Test-Path "$output.error") { throw [IO.File]::ReadAllText("$output.error") }
    # 大写锁定打开时，输入法不处理字母。
    $capsLock = [Console]::CapsLock
    if ($capsLock) { Press 0x14 }
    & $action $process.Id $output
  } finally {
    if ($capsLock) { [Native]::Key(0x14, $false); [Native]::Key(0x14, $true) }
    Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue }
}
function Read-Text($path) { Start-Sleep -Milliseconds 400; [IO.File]::ReadAllText($path) }
function Modules($id) { (Get-Process -Id $id).Modules | ForEach-Object ModuleName }

# 文字服务和语言配置的 GUID，与 WeaselTSF/Globals.cpp 一致。
$tips = @{
  ours = 'A67B0BA5-D9FD-409B-953A-4F0CA576EDE9', '504890D7-DB35-4175-B616-8E621E5BB7D2'
  # 系统自带的微软拼音，外观以它为准。
  microsoft = '81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E', 'FA550B04-5AD7-411F-A5AC-CA038EC515D7'
  stock = 'A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A', '3D02CAB6-2B8E-4781-BA20-1C9267529467'
}
# 切换系统和程序的深浅色，返回原来的值。
function Set-Theme($light) {
  $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
  $previous = (Get-ItemProperty $key).AppsUseLightTheme
  if ($previous -ne $light) {
    Set-ItemProperty $key AppsUseLightTheme $light
    Set-ItemProperty $key SystemUsesLightTheme $light
    [Native]::NotifyTheme()
    Start-Sleep 2
  }
  $previous
}
