# 静默安装最近编译的安装包。在登录的桌面中运行，见 remote-desktop.sh。
$ErrorActionPreference = 'Stop'
$package = Get-ChildItem "$PSScriptRoot\..\dist\rhyme-windows-*.exe" | Sort-Object LastWriteTime | Select-Object -Last 1
$process = Start-Process -PassThru $package.FullName '/S'
$null = $process.Handle
if (-not $process.WaitForExit(180000)) { throw '安装超时' }
Write-Host "$($package.Name)：$($process.ExitCode)"
Start-Sleep 3
exit $process.ExitCode
