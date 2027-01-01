# 在 Windows 开发机上安装编译小狼毫分支和设置程序需要的工具。需要管理员权限，可重复运行，已安装的会跳过。
# 版本和校验值都固定在下面，升级时一起修改。文件必须带 BOM，否则 Windows PowerShell 会把中文读成乱码。
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$downloads = Join-Path $env:TEMP 'rime-windows-setup'
$libraries = 'C:\Libraries'
New-Item -ItemType Directory -Force $downloads, $libraries | Out-Null

function Get-Verified($url, $name, $sha256) {
  $path = Join-Path $downloads $name
  if (-not (Test-Path $path) -or (Get-FileHash $path).Hash -ne $sha256) {
    # Invoke-WebRequest 会把大文件放进内存，而且很慢。SourceForge 只对非浏览器直接返回文件。
    & curl.exe -fsSL --retry 3 -A Wget -o $path $url
    if ($LASTEXITCODE) { throw "下载失败：$name" }
  }
  $actual = (Get-FileHash $path).Hash
  if ($actual -ne $sha256) { Remove-Item $path; throw "$name 校验失败：$actual" }
  $path
}

function Install($name, $path, $arguments) {
  Write-Output "$(Get-Date -Format HH:mm:ss) 安装 $name"
  $process = Start-Process -PassThru -Wait $path $arguments
  # 3010 表示成功，但需要重启。
  if ($process.ExitCode -notin 0, 3010) { throw "$name 安装失败：$($process.ExitCode)" }
  if ($process.ExitCode -eq 3010) { Write-Output "$name 需要重启后生效" }
}

if (-not (Test-Path 'C:\Program Files\Git\cmd\git.exe')) {
  Install 'Git' (Get-Verified 'https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/Git-2.56.1.2-64-bit.exe' 'git.exe' '4666c08263a3d9e2b2631cc27a4b4b4fac67ce9815470b8fe10219dc09bd8b1f') '/VERYSILENT /NORESTART /SUPPRESSMSGBOXES'
}
if (-not (Test-Path 'C:\Program Files\7-Zip\7z.exe')) {
  Install '7-Zip' (Get-Verified 'https://github.com/ip7z/7zip/releases/download/26.07/7z2607-x64.exe' '7z.exe' '8e060d5a418d7f546bfe731676c8eccf7955f529f17b15a33bf4059200c37e49') '/S'
}
if (-not (Test-Path 'C:\Program Files\Go\bin\go.exe')) {
  $msi = Get-Verified 'https://go.dev/dl/go1.27.5.windows-amd64.msi' 'go.msi' 'aa4ca18ae9a33bf7b2ef598cd761df627b8b20f1eca38b9e45ea57e65fd3d164'
  Install 'Go' 'msiexec.exe' "/i `"$msi`" /qn /norestart"
}
if (-not (Test-Path "${env:ProgramFiles(x86)}\NSIS\makensis.exe")) {
  Install 'NSIS' (Get-Verified 'https://sourceforge.net/projects/nsis/files/NSIS%203/3.13/nsis-3.13-setup.exe/download' 'nsis.exe' 'db9a1038bbc0e53fef24f423fd609979bd578e942f1be1198db186d1c42652a3') '/S'
}

# 版本与小狼毫的 CI 一致：VS 2022（v143）和 SDK 19041。
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$hasTools = (Test-Path $vswhere) -and (& $vswhere -products * -version '[17,18)' -requires Microsoft.VisualStudio.Component.VC.ATL -property installationPath)
if (-not $hasTools) {
  $path = Join-Path $downloads 'vs_BuildTools.exe'
  & curl.exe -fsSL --retry 3 -o $path 'https://aka.ms/vs/17/release/vs_BuildTools.exe'
  # 这个地址总是指向最新版，没有固定的校验值，改为检查微软的签名。
  $signature = Get-AuthenticodeSignature $path
  if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw 'Visual Studio 安装程序的签名无效' }
  $components = 'Workload.VCTools', 'Component.VC.Tools.x86.x64', 'Component.VC.ATL', 'Component.VC.ATLMFC', 'Component.VC.CMake.Project', 'Component.Windows10SDK.19041' | ForEach-Object { "--add Microsoft.VisualStudio.$_" }
  Install 'Visual Studio 2022 生成工具' $path "--quiet --wait --norestart --nocache $($components -join ' ')"
}

$boost = Join-Path $libraries 'boost_1_84_0'
if (-not (Test-Path "$boost\boost\version.hpp")) {
  $archive = Get-Verified 'https://archives.boost.io/release/1.84.0/source/boost_1_84_0.7z' 'boost.7z' '81a4d10075731966477276c47324ecd9cac02da49899d36c48eba66e40014f25'
  Write-Output "$(Get-Date -Format HH:mm:ss) 解压 Boost"
  & 'C:\Program Files\7-Zip\7z.exe' x $archive "-o$libraries" -y -bso0 -bsp0
  if ($LASTEXITCODE) { throw '解压 Boost 失败' }
}
[Environment]::SetEnvironmentVariable('BOOST_ROOT', $boost, 'Machine')
Write-Output "$(Get-Date -Format HH:mm:ss) 完成"
