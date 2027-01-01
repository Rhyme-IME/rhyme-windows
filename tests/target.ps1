# typing.ps1 使用的输入窗口：把文本框的内容实时写入文件。
param([string]$Output, [Parameter(Mandatory)][guid]$Clsid, [Parameter(Mandatory)][guid]$Profile, [int]$Y = 200, [string]$Background = "White")
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
[ComImport, Guid("71C6E74C-0F28-11D8-A82A-00065B84435C"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ITfInputProcessorProfileMgr {
  [PreserveSig] int ActivateProfile(uint type, ushort language, ref Guid clsid, ref Guid profile, IntPtr layout, uint flags);
}
[ComImport, Guid("33C53A50-F456-4884-B049-85FD643ECFED")] class InputProcessorProfiles { }
public static class Ime {
  // 1 是文字服务；0x20000000 只对当前会话生效，不改用户的默认输入法。
  public static int Activate(Guid clsid, Guid profile) {
    return ((ITfInputProcessorProfileMgr)new InputProcessorProfiles()).ActivateProfile(1, 0x0804, ref clsid, ref profile, IntPtr.Zero, 0x20000000);
  }
}
'@
$form = New-Object Windows.Forms.Form -Property @{ Text = "rime-windows 测试 $([IntPtr]::Size * 8) 位"; StartPosition = 'Manual'; Location = "200,$Y"; Size = '700,320'; TopMost = $true }
$box = New-Object Windows.Forms.TextBox -Property @{ Multiline = $true; Dock = 'Fill'; Font = New-Object Drawing.Font('Microsoft YaHei UI', 14) }
$box.BackColor = $Background
if ($box.BackColor.GetBrightness() -lt 0.5) { $box.ForeColor = 'White' }
$form.Controls.Add($box)
$save = { [IO.File]::WriteAllText($Output, $box.Text) }
$box.Add_TextChanged($save)
$form.Add_Shown({
  $form.Activate(); $box.Focus()
  $result = [Ime]::Activate($Clsid, $Profile)
  if ($result) { [IO.File]::WriteAllText("$Output.error", ('激活输入法失败：0x{0:X8}' -f $result)) }
  & $save
})
[Windows.Forms.Application]::Run($form)
