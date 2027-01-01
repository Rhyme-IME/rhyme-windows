# 在不同缩放比例下截取候选窗和中英提示，结束后恢复原来的比例。
param([string]$Captures = "$PSScriptRoot\..\captures", [int[]]$Steps = @(2, 4))
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
# 系统设置使用的接口，没有公开文档。数值是相对推荐比例的档位，每档 25%。
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Scale {
  [StructLayout(LayoutKind.Sequential)] struct HEADER { public int type, size; public uint low; public int high; public uint id; }
  [StructLayout(LayoutKind.Sequential)] struct GET { public HEADER header; public int min, current, max; }
  [StructLayout(LayoutKind.Sequential)] struct SET { public HEADER header; public int value; }
  [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
  [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint paths, byte[] path, ref uint modes, byte[] mode, IntPtr id);
  [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(ref GET info);
  [DllImport("user32.dll")] static extern int DisplayConfigSetDeviceInfo(ref SET info);
  static HEADER Source(int type, int size) {
    uint paths, modes;
    GetDisplayConfigBufferSizes(2, out paths, out modes);
    var path = new byte[paths * 72]; var mode = new byte[modes * 64];
    if (QueryDisplayConfig(2, ref paths, path, ref modes, mode, IntPtr.Zero) != 0) throw new Exception("读取显示器失败");
    return new HEADER { type = type, size = size, low = BitConverter.ToUInt32(path, 0), high = BitConverter.ToInt32(path, 4), id = BitConverter.ToUInt32(path, 8) };
  }
  public static int[] Read() {
    var info = new GET { header = Source(-3, Marshal.SizeOf(typeof(GET))) };
    if (DisplayConfigGetDeviceInfo(ref info) != 0) throw new Exception("读取缩放失败");
    return new[] { info.min, info.current, info.max };
  }
  public static void Write(int value) {
    var info = new SET { header = Source(-4, Marshal.SizeOf(typeof(SET))), value = value };
    if (DisplayConfigSetDeviceInfo(ref info) != 0) throw new Exception("设置缩放失败");
  }
}
'@
$range = [Scale]::Read()
Write-Host "缩放档位：最小 $($range[0])，当前 $($range[1])，最大 $($range[2])"
try {
  foreach ($step in $Steps) {
    $value = $range[0] + $step
    if ($value -gt $range[2]) { Write-Host "不支持 $(100 + 25 * $step)%"; continue }
    [Scale]::Write($value)
    Start-Sleep 4
    With-Target 64 $tips['ours'] {
      param($id, $output)
      [Native]::Move(1200, 740)
      Type-Letters 'asdasd'; Start-Sleep -Milliseconds 900
      Capture "ours-scale$(100 + 25 * $step)"
      Press 0x1B; Start-Sleep -Milliseconds 400
      Press 0xA0; Start-Sleep -Milliseconds 400
      Capture "ours-scale$(100 + 25 * $step)-en"
      Press 0xA0
    }
  }
} finally { [Scale]::Write($range[1]); Start-Sleep 3 }
Write-Host "已恢复：$([Scale]::Read()[1])"
exit $script:failures
