# 在 GitHub Actions 中检查安装包能否安装、部署和卸载。没有登录的桌面，不测试打字。
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$package = (Resolve-Path "$PSScriptRoot\..\dist\rhyme-windows.exe").Path
$process = [Diagnostics.Process]::Start($package, '/S')
if (-not $process.WaitForExit(300000)) { throw '安装超时' }
if ($process.ExitCode) { throw "安装失败：$($process.ExitCode)" }
$root = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows').WeaselRoot
if (-not (Test-Path "$env:LOCALAPPDATA\rime-windows\user\build\wanxiang.schema.yaml")) { throw '没有部署万象' }
Start-Process -Wait "$root\uninstall.exe" "/S _?=$root"
if (Test-Path "$root\data") { throw '没有卸载干净' }
Write-Host '安装、部署和卸载正常'
