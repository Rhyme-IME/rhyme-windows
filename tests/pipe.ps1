# 多个程序同时连接输入法服务时，每次请求都必须得到回应。
# 程序在界面线程中等待回应，没有回应时整个程序会卡死。
# 只查询和试打，不上屏，不影响词库。
param([int]$Count = 20000)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
public static class PipeStress {
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateFileW(string name, uint access, uint share, IntPtr security, uint creation, uint flags, IntPtr template);
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool WaitNamedPipeW(string name, uint timeout);
  [DllImport("kernel32", SetLastError = true)] static extern bool SetNamedPipeHandleState(IntPtr pipe, ref uint mode, IntPtr count, IntPtr timeout);
  [DllImport("kernel32", SetLastError = true)] static extern bool WriteFile(IntPtr pipe, byte[] data, int size, out int written, IntPtr overlapped);
  [DllImport("kernel32", SetLastError = true)] static extern bool ReadFile(IntPtr pipe, byte[] data, int size, out int read, IntPtr overlapped);
  [DllImport("kernel32", SetLastError = true)] static extern bool PeekNamedPipe(IntPtr pipe, IntPtr data, int size, IntPtr read, out int available, IntPtr left);
  [DllImport("kernel32")] static extern bool CloseHandle(IntPtr handle);
  const int Timeout = 10000;
  const uint Echo = 0x8001, Start = 0x8002, End = 0x8003, Key = 0x8004, FocusIn = 0x8006, FocusOut = 0x8007, Position = 0x8008, Clear = 0x800C;
  public static int Ok, Hung, Failed;
  public static long Slowest;
  static readonly object Lock = new object();

  // 连接方式与输入法的 DLL 相同。
  static IntPtr Connect(string name) {
    for (;;) {
      IntPtr pipe = CreateFileW(name, 0xC0000000, 0, IntPtr.Zero, 3, 0, IntPtr.Zero);
      if (pipe != new IntPtr(-1)) {
        uint mode = 2;
        SetNamedPipeHandleState(pipe, ref mode, IntPtr.Zero, IntPtr.Zero);
        return pipe;
      }
      if (Marshal.GetLastWin32Error() != 231) return IntPtr.Zero;
      WaitNamedPipeW(name, 500);
    }
  }

  // DLL 会一直等待，这里改为限时，才能统计没有回应的次数。
  static bool Send(IntPtr pipe, uint command, uint w, uint l, string body, out uint result) {
    result = 0;
    byte[] text = Encoding.Unicode.GetBytes(body), data = new byte[12 + text.Length];
    BitConverter.GetBytes(command).CopyTo(data, 0);
    BitConverter.GetBytes(w).CopyTo(data, 4);
    BitConverter.GetBytes(l).CopyTo(data, 8);
    text.CopyTo(data, 12);
    int size, available = 0;
    var clock = Stopwatch.StartNew();
    bool alive = WriteFile(pipe, data, data.Length, out size, IntPtr.Zero);
    while (alive && available == 0 && clock.ElapsedMilliseconds < Timeout) {
      alive = PeekNamedPipe(pipe, IntPtr.Zero, 0, IntPtr.Zero, out available, IntPtr.Zero);
      if (available == 0) Thread.Sleep(clock.ElapsedMilliseconds < 5 ? 0 : 1);
    }
    if (!alive) { Interlocked.Increment(ref Failed); return false; }
    if (available == 0) { Interlocked.Increment(ref Hung); return false; }
    byte[] answer = new byte[65536];
    ReadFile(pipe, answer, answer.Length, out size, IntPtr.Zero);
    result = BitConverter.ToUInt32(answer, 0);
    lock (Lock) Slowest = Math.Max(Slowest, clock.ElapsedMilliseconds);
    return true;
  }

  static void Once(string name, bool typing) {
    IntPtr pipe = Connect(name);
    if (pipe == IntPtr.Zero) { Interlocked.Increment(ref Failed); return; }
    try {
      uint id, ignored;
      if (!typing) { if (Send(pipe, Echo, 0, 0, "", out ignored)) Interlocked.Increment(ref Ok); return; }
      if (!Send(pipe, Start, 0, 0, "action=session\nsession.client_app=pipe-test.exe\nsession.client_type=tsf\n.\n", out id)) return;
      if (Send(pipe, FocusIn, 0, id, "", out ignored) && Send(pipe, Position, 0x14064064, id, "", out ignored) &&
          Send(pipe, Key, 'n', id, "", out ignored) && Send(pipe, Clear, 0, id, "", out ignored) &&
          Send(pipe, FocusOut, 0, id, "", out ignored) && Send(pipe, End, 0, id, "", out ignored)) Interlocked.Increment(ref Ok);
    } finally { CloseHandle(pipe); }
  }

  // 一个程序发出请求后不读取回应（例如被系统挂起），其他程序不能受影响。返回其他程序得到回应的毫秒数，没有回应时返回 -1。
  public static long Stalled(string name) {
    IntPtr stalled = Connect(name), other = IntPtr.Zero;
    try {
      byte[] data = new byte[12];
      BitConverter.GetBytes(Echo).CopyTo(data, 0);
      int size; uint ignored;
      WriteFile(stalled, data, data.Length, out size, IntPtr.Zero);
      Thread.Sleep(300);
      var clock = Stopwatch.StartNew();
      other = Connect(name);
      return Send(other, Echo, 0, 0, "", out ignored) ? clock.ElapsedMilliseconds : -1;
    } finally { CloseHandle(stalled); if (other != IntPtr.Zero) CloseHandle(other); }
  }

  public static void Run(string name, int threads, int count, bool typing) {
    Ok = Hung = Failed = 0; Slowest = 0;
    var list = new List<Thread>();
    for (int i = 0; i < threads; i++) {
      var thread = new Thread(() => { for (int n = 0; n < count / threads; n++) Once(name, typing); });
      list.Add(thread); thread.Start();
    }
    foreach (var thread in list) thread.Join();
  }
}
'@
$pipe = "\\.\pipe\$env:USERNAME\RimeWindowsNamedPipe"
$failures = 0
$elapsed = [PipeStress]::Stalled($pipe)
$passed = $elapsed -ge 0 -and $elapsed -lt 1000
if (-not $passed) { $failures++ }
"$(if ($passed) { '通过' } else { '失败' }) 一个程序不读取回应时，其他程序仍有回应：$elapsed 毫秒"
foreach ($case in @(@('只连接', $Count, $false), @('获得焦点并打字', [int]($Count / 20), $true))) {
  $name, $total, $typing = $case
  $before = (Get-Process RimeWindowsServer).Handles
  [PipeStress]::Run($pipe, 8, $total, $typing)
  Start-Sleep 1
  $leaked = (Get-Process RimeWindowsServer).Handles - $before
  $passed = [PipeStress]::Hung -eq 0 -and [PipeStress]::Failed -eq 0 -and [PipeStress]::Ok -eq $total
  if (-not $passed) { $failures++ }
  "$(if ($passed) { '通过' } else { '失败' }) ${name}：$total 次，成功 $([PipeStress]::Ok)，没有回应 $([PipeStress]::Hung)，断开 $([PipeStress]::Failed)，最慢 $([PipeStress]::Slowest) 毫秒，句柄增加 $leaked"
}
exit $failures
