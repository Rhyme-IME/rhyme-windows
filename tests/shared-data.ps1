# 验证万象可以放在用户目录的版本文件夹中，文件夹不存在时退回安装目录。需要已安装，在登录的桌面中运行。
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$install = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows').WeaselRoot
$user = "$env:LOCALAPPDATA\rime-windows\user"
$copy = "$env:LOCALAPPDATA\rime-windows\wanxiang\test"
$key = 'HKCU:\Software\rime-windows'
$script:failures = 0
function Check($name, $condition, $detail = '') {
  if ($condition) { Write-Host "通过  $name" } else { $script:failures++; Write-Host "失败  $name  $detail" }
}
function Deploy {
  $process = Start-Process -PassThru "$install\RimeWindowsDeployer.exe" '/deploy'
  $null = $process.Handle
  if (-not $process.WaitForExit(120000)) { throw '部署超时' }
  $process.ExitCode
}
function Get-PageSize { [regex]::Match([IO.File]::ReadAllText("$user\build\default.yaml"), 'page_size:\s*(\d+)').Groups[1].Value }
$previous = (Get-ItemProperty $key).SharedDataDir
try {
  New-Item -ItemType Directory -Force $copy | Out-Null
  Copy-Item -Recurse -Force "$install\data\*" $copy
  # 改一个值，用来区分实际读取的是哪一份。
  $default = [IO.File]::ReadAllText("$copy\default.yaml")
  [IO.File]::WriteAllText("$copy\default.yaml", ($default -replace 'page_size: 6', 'page_size: 5'))
  Set-ItemProperty $key SharedDataDir $copy
  Check '部署用户目录中的万象' ((Deploy) -eq 0)
  Check '使用用户目录中的万象' ((Get-PageSize) -eq '5') (Get-PageSize)
  Remove-Item -Recurse -Force $copy
  Check '文件夹不存在时仍能部署' ((Deploy) -eq 0)
  Check '退回安装目录中的万象' ((Get-PageSize) -eq '6') (Get-PageSize)
} finally {
  if ($previous) { Set-ItemProperty $key SharedDataDir $previous } else { Remove-ItemProperty $key SharedDataDir -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $copy -ErrorAction SilentlyContinue
}
Write-Host "结果：$script:failures 项失败"
exit $script:failures
