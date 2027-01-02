# 编译小狼毫分支并生成安装包。在 Windows 上运行，需要先运行 setup-dev.ps1。
# 第一次要编译 Boost，约十几分钟，之后只编译改过的文件。
param(
  # 小狼毫源码目录，默认是子模块。编译原版用来对照时指定其他目录。
  [string]$Source,
  [switch]$NoInstaller
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root = Split-Path $PSScriptRoot
if (-not $Source) { $Source = "$root\vendor\weasel" }
$Source = (Resolve-Path $Source).Path
$downloads = "$root\build\downloads"
New-Item -ItemType Directory -Force $downloads, "$root\dist" | Out-Null

$versions = @{}
Get-Content "$root\versions.conf" -Encoding UTF8 | Where-Object { $_ -match '^(\w+)=(.+)$' } | ForEach-Object { $versions[$Matches[1]] = $Matches[2] }
$product = (Get-Content "$root\VERSION" -Encoding UTF8).Trim()

# 不用 Write-Output：在有返回值的函数里调用时，会混进返回值。
function Step($text) { Write-Host "$(Get-Date -Format HH:mm:ss) $text" }
function Invoke-Checked($name, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE) { throw "${name}失败：$LASTEXITCODE" }
}
function Get-Verified($url, $name, $sha256) {
  $path = "$downloads\$name"
  if (-not (Test-Path $path) -or (Get-FileHash $path).Hash -ne $sha256) {
    Step "下载 $name"
    Invoke-Checked "下载 $name " { curl.exe -fsSL --retry 3 -o $path $url }
    $actual = (Get-FileHash $path).Hash
    if ($actual -ne $sha256) { Remove-Item $path; throw "$name 校验失败：$actual" }
  }
  $path
}

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$studio = & $vswhere -products * -version '[17,18)' -property installationPath | Select-Object -First 1
if (-not $studio) { throw '没有找到 Visual Studio 2022 生成工具，需要先运行 setup-dev.ps1' }

$boost = [Environment]::GetEnvironmentVariable('BOOST_ROOT', 'Machine')
if (-not (Test-Path "$boost\stage\lib\libboost_serialization-vc143-mt-s-x64-1_84.lib")) {
  Step '编译 Boost'
  Push-Location $boost
  if (-not (Test-Path b2.exe)) { Invoke-Checked '准备 Boost ' { cmd /c 'bootstrap.bat > bootstrap.out 2>&1' } }
  # Boost 1.84 按 14.3x 推算 vcvarsall.bat 的位置，而新的 VS 2022 是 14.4x，会找错，所以直接指定。
  $setup = "$studio\VC\Auxiliary\Build\vcvarsall.bat".Replace('\', '/')
  [IO.File]::WriteAllText("$boost\project-config.jam", "using msvc : 14.3 : : <setup>`"$setup`" ;`n")
  foreach ($bits in 32, 64) {
    # 参数与小狼毫的 build.bat 相同，只去掉不用的 Debug 和动态库。
    Invoke-Checked "编译 Boost ($bits 位)" { .\b2.exe "-j$env:NUMBER_OF_PROCESSORS" -d0 --with-filesystem --with-json --with-locale --with-regex --with-serialization --with-system --with-thread define=BOOST_USE_WINAPI_VERSION=0x0603 toolset=msvc-14.3 variant=release link=static runtime-link=static threading=multi architecture=x86 "address-model=$bits" stage }
  }
  Pop-Location
}

# 把 Visual Studio 的环境变量带进当前进程。
cmd /c "`"$studio\Common7\Tools\VsDevCmd.bat`" -arch=amd64 -host_arch=amd64 -winsdk=10.0.19041.0 -no_logo && set" | Where-Object { $_ -match '^([^=]+)=(.*)$' } | ForEach-Object { Set-Item "env:$($Matches[1])" $Matches[2] }

# 官方 librime，自带 lua 和 octagram 插件。
$version = $versions.LIBRIME_VERSION
foreach ($arch in 'x64', 'x86') {
  $archive = Get-Verified "https://github.com/rime/librime/releases/download/$version/rime-$version-Windows-msvc-$arch.7z" "librime-$version-$arch.7z" $versions["LIBRIME_$($arch.ToUpper())_SHA256"]
  $target = "$root\build\librime-$version-$arch"
  if (-not (Test-Path "$target\dist\lib\rime.dll")) { Invoke-Checked '解压 librime ' { & 'C:\Program Files\7-Zip\7z.exe' x $archive "-o$target" -y -bso0 -bsp0 } }
}
$x64 = "$root\build\librime-$version-x64\dist"
$x86 = "$root\build\librime-$version-x86\dist"
New-Item -ItemType Directory -Force "$Source\output\Win32" | Out-Null
Copy-Item "$x64\include\rime_*.h" "$Source\include"
Copy-Item "$x64\lib\rime.lib" "$Source\lib64"
Copy-Item "$x86\lib\rime.lib" "$Source\lib"
Copy-Item "$x64\lib\rime.dll" "$Source\output"

$env:BOOST_ROOT = $boost
$env:PLATFORM_TOOLSET = 'v143'
$env:VERSION_MAJOR, $env:VERSION_MINOR, $env:VERSION_PATCH = 0, 18, 0
$env:PRODUCT_VERSION = $env:FILE_VERSION = '0.18.0.0'
Push-Location $Source
try {
  Invoke-Checked '生成编译参数' { cscript.exe //nologo render.js weasel.props BOOST_ROOT PLATFORM_TOOLSET VERSION_MAJOR VERSION_MINOR VERSION_PATCH PRODUCT_VERSION FILE_VERSION }
  $common = '/m', '/nologo', '/v:minimal', '/clp:ErrorsOnly;Summary', '/p:Configuration=Release', '/p:WindowsTargetPlatformVersion=10.0.19041.0'
  Step '编译 64 位'
  Invoke-Checked '编译 64 位' { msbuild.exe weasel.sln @common /p:Platform=x64 '/t:WeaselTSF;WeaselServer;WeaselDeployer' }
  # 32 位程序加载 32 位的 DLL，安装工具只有 32 位。
  Step '编译 32 位'
  Invoke-Checked '编译 32 位' { msbuild.exe weasel.sln @common /p:Platform=Win32 '/t:WeaselTSF;WeaselSetup' }
} finally { Pop-Location }
if ($NoInstaller) { Step '完成'; return }

$archive = Get-Verified "https://github.com/amzxyz/rime-wanxiang/releases/download/v$($versions.WANXIANG_VERSION)/rime-wanxiang-base.zip" "wanxiang-$($versions.WANXIANG_VERSION).zip" $versions.WANXIANG_SHA256
$wanxiang = "$root\build\wanxiang"
if (-not (Test-Path "$wanxiang\version.txt") -or (Get-Content "$wanxiang\version.txt").Trim().TrimStart('v') -ne $versions.WANXIANG_VERSION) {
  if (Test-Path $wanxiang) { Remove-Item -Recurse -Force $wanxiang }
  Invoke-Checked '解压万象' { & 'C:\Program Files\7-Zip\7z.exe' x $archive "-o$wanxiang" -y -bso0 -bsp0 }
}

# 插件与 iOS、Mac 共用，是 Git 子模块。
$plugin = "$root\plugins\smart-english"
if (-not (Test-Path "$plugin\plugin.json")) { throw '缺少插件，需要先运行 git submodule update --init' }
$plugins = "$root\build\plugins"
if (Test-Path $plugins) { Remove-Item -Recurse -Force $plugins }
New-Item -ItemType Directory -Force "$plugins\plugins\smart_english", "$plugins\lua" | Out-Null
Copy-Item "$plugin\plugin.json" "$plugins\plugins\smart_english"
Copy-Item "$plugin\lua\*.lua" "$plugins\lua"

Step '编译设置程序'
$settings = "$root\build\RimeWindowsSettings.exe"
Push-Location "$root\app\frontend"
try {
  # 依赖没有变化时不重新安装。
  $lock = (Get-FileHash package-lock.json).Hash
  if (-not (Test-Path node_modules\.lock) -or (Get-Content node_modules\.lock) -ne $lock) {
    Invoke-Checked '安装前端依赖' { npm.cmd ci --no-audit --no-fund --loglevel=error }
    Set-Content node_modules\.lock $lock
  }
  Invoke-Checked '编译前端' { npm.cmd run build --silent -- --logLevel warn }
  Set-Location "$root\app"
  # 图标、高分屏声明和版本信息。图标的编号必须是 3，Wails 用它作为窗口图标。
  $info = @{ FileDescription = '韵设置'; ProductName = '韵'; FileVersion = $product; ProductVersion = $product }
  $resource = @{
    RT_GROUP_ICON = @{ '#3' = @{ '0000' = 'settings.ico' } }
    RT_MANIFEST = @{ '#1' = @{ '0409' = '../packaging/settings.manifest' } }
    RT_VERSION = @{ '#1' = @{ '0000' = @{ fixed = @{ file_version = $product; product_version = $product }; info = @{ '0804' = $info } } } }
  } | ConvertTo-Json -Depth 8
  [IO.File]::WriteAllText("$root\build\winres.json", $resource, (New-Object Text.UTF8Encoding $false))
  # 路径相对于 winres.json。
  Copy-Item "$Source\resource\rhyme.ico" "$root\build\settings.ico"
  Invoke-Checked '生成资源' { go.exe run github.com/tc-hib/go-winres@v0.3.3 make --arch amd64 --in "$root\build\winres.json" --out rsrc }
  Invoke-Checked '编译设置程序' { go.exe build -trimpath -tags 'desktop,production' -ldflags "-s -w -H windowsgui -X main.version=$product" -o $settings . }
} finally { Pop-Location }

Step '生成安装包'
# 要安装的文件全部集中到这里，再生成文件表。安装程序只按文件表删除，不会删除用户放进去的文件。
$package = "$root\build\package"
if (Test-Path $package) { Remove-Item -Recurse -Force $package }
New-Item -ItemType Directory -Force "$package\data" | Out-Null
@{
  'weasel.dll' = "$Source\output\weasel.dll"
  'weaselx64.dll' = "$Source\output\weaselx64.dll"
  'rime.dll' = "$Source\output\rime.dll"
  'RimeWindowsServer.exe' = "$Source\output\WeaselServer.exe"
  'RimeWindowsDeployer.exe' = "$Source\output\WeaselDeployer.exe"
  'RimeWindowsSetup.exe' = "$Source\output\WeaselSetup.exe"
  'RimeWindowsSettings.exe' = $settings
  'WeaselLanguageProfile.ps1' = "$Source\WeaselSetup\WeaselLanguageProfile.ps1"
  'start_service.bat' = "$Source\output\start_service.bat"
  'stop_service.bat' = "$Source\output\stop_service.bat"
  'LICENSE.txt' = "$Source\LICENSE.txt"
  'THIRD_PARTY_NOTICES.txt' = "$root\packaging\THIRD_PARTY_NOTICES.txt"
}.GetEnumerator() | ForEach-Object { Copy-Item $_.Value "$package\$($_.Key)" }
# 后面的覆盖前面的同名文件。
foreach ($directory in $wanxiang, "$root\resources", $plugins) { Copy-Item -Recurse -Force "$directory\*" "$package\data" }
# 不属于万象的文件。单独更新万象后，设置程序按这份清单把它们复制到新版本中。
$overlay = foreach ($directory in "$root\resources", $plugins) { Get-ChildItem $directory -Recurse -File | ForEach-Object { $_.FullName.Substring($directory.Length + 1) } }
[IO.File]::WriteAllLines("$package\data\overlay.txt", [string[]]$overlay, (New-Object Text.UTF8Encoding $false))
# 先列文件，再由内到外列文件夹。卸载程序在安装时生成，不在 package 中。
$files = @(Get-ChildItem $package -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($package.Length + 1) }) + 'uninstall.exe'
$directories = @(Get-ChildItem $package -Recurse -Directory -Force | ForEach-Object { $_.FullName.Substring($package.Length + 1) + '\' } | Sort-Object Length -Descending)
$invalid = $files | Where-Object { $_ -eq 'files.txt' -or $_.Contains('..') }
if ($invalid) { throw "文件名不能用于安装：$($invalid -join '，')" }
# NSIS 按 UTF-16 读取，不带 BOM。
[IO.File]::WriteAllLines("$root\build\files.txt", [string[]]($files + $directories), (New-Object Text.UnicodeEncoding $false, $false))
Invoke-Checked '生成安装包' { & "${env:ProgramFiles(x86)}\NSIS\makensis.exe" /V2 /INPUTCHARSET UTF8 "/DVERSION=$product" "/DWEASEL=$Source" "/DPACKAGE=$package" "/DFILES=$root\build\files.txt" "/DOUTPUT=$root\dist\rhyme-windows-$product.exe" "$root\packaging\install.nsi" }
Step "完成：dist\rhyme-windows-$product.exe"
