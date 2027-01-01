# 在真实的窗口中打字，验证输入法能用、能互切，并截图。需要两个输入法都已安装，在登录的桌面中运行。
param([string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
foreach ($case in @('ours', 64), @('ours', 32), @('stock', 64), @('ours', 64)) {
  $name, $bits = $case
  $dll = if ($name -eq 'ours') { 'rimewindows.dll' } else { 'weasel.dll' }
  $label = "$(if ($name -eq 'ours') { '我们的' } else { '原版' }) $bits 位"
  With-Target $bits $tips[$name] {
    param($id, $output)
    Type-Letters 'nihao'
    Start-Sleep -Milliseconds 700
    Capture "$name-$bits"
    Press 0x20
    $text = Read-Text $output
    Check "$label 输入 nihao 加空格" ($text -eq '你好') "[$text]"
    if ($bits -eq 64 -or [IntPtr]::Size -eq 4) { Check "$label 加载 $dll" ((Modules $id) -contains $dll) }
    if ($name -ne 'ours') { return }
    Type-Letters 'zhongwen'; Press 0x0D
    $text = Read-Text $output
    Check "$label 回车上屏编码" ($text -like '你好zhongwen*') "[$text]"
    # 左 Shift 切换到英文，再切回来。
    Press 0xA0; Type-Letters 'abc'
    $text = Read-Text $output
    Check "$label Shift 切换英文" ($text -like '*abc') "[$text]"
    Press 0xA0; Type-Letters 'shijie'; Press 0x20
    $text = Read-Text $output
    Check "$label Shift 切回中文" ($text -like '*世界') "[$text]"
    # 两端的大写锁定不一致时，RustDesk 在每个按键前后各按一次大写锁定。
    Press 0x14
    Type-Wrapped 'nihao'; Press-Wrapped 0x20
    $text = Read-Text $output
    Check "$label RustDesk 输入中文" ($text -like '*世界你好') "[$text]"
    Press-Wrapped 0xA0; Type-Wrapped 'abc'
    $text = Read-Text $output
    Check "$label RustDesk 输入英文" ($text -clike '*你好abc') "[$text]"
    Press 0xA0; Type-Letters 'def'
    $text = Read-Text $output
    Check "$label 大写锁定输入大写" ($text -clike '*你好abcDEF') "[$text]"
    Press 0x14; Type-Letters 'nihao'; Press 0x20
    $text = Read-Text $output
    Check "$label 关闭大写锁定后恢复中文" ($text -clike '*abcDEF你好') "[$text]"
  }
}
Write-Host "结果：$script:failures 项失败"
exit $script:failures
