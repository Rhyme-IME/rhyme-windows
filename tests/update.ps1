# 测试万象和语法模型的更新、失败时保留原版本、退回，以及程序升级后的选择。发布信息和文件由本机的服务提供，不访问 GitHub。
# 需要已安装，在登录的桌面中运行，结束后恢复原来的版本和词库。
param([Parameter(Mandatory)][string]$Ours, [string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
. "$PSScriptRoot\service.ps1"
Add-Type -AssemblyName System.IO.Compression.FileSystem
$Ours = (Resolve-Path $Ours).Path
$current = (Get-Content "$install\data\version.txt").Trim().TrimStart('v')
$next = '90.0.0'
function Get-Shared { (Get-ItemProperty 'HKCU:\Software\rime-windows').SharedDataDir }
function Write-Json($path, $value) { New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null; [IO.File]::WriteAllText($path, ($value | ConvertTo-Json -Depth 6)) }
function Publish($repository, $release, $tag, $name, $file, $digest) {
  if (-not $digest) { $digest = (Get-FileHash $file).Hash.ToLower() }
  Write-Json "$work\api\repos\$repository\releases\$release" @{ tag_name = $tag; assets = @(@{ name = $name; browser_download_url = "http://127.0.0.1:$apiPort/files/$(Split-Path -Leaf $file)"; digest = "sha256:$digest"; size = (Get-Item $file).Length }) }
}
# 改动随程序安装的万象后重新打包，当作新版本。
function New-Package($name, $version, [scriptblock]$change) {
  $folder = "$work\package"; if (Test-Path $folder) { Remove-Item -Recurse -Force $folder }
  Copy-Item -Recurse "$install\data" $folder
  [IO.File]::WriteAllText("$folder\version.txt", "v$version`n")
  # 发布的万象中没有我们的文件，样式也是原来的。
  Get-Content "$folder\overlay.txt" | Where-Object { $_ } | ForEach-Object { Remove-Item "$folder\$_" }
  Remove-Item "$folder\overlay.txt"; Set-Content "$folder\weasel.yaml" 'config_version: "1"'
  & $change $folder
  New-Item -ItemType Directory -Force "$work\api\files" | Out-Null
  $file = "$work\api\files\$name"; Remove-Item $file -ErrorAction SilentlyContinue
  [IO.Compression.ZipFile]::CreateFromDirectory($folder, $file)
  $file
}
function Check-Typing($label) {
  With-Target 64 $tips.ours {
    param($id, $output)
    Type-Letters 'nihao'; Start-Sleep -Milliseconds 700; Press 0x20
    $text = Read-Text $output
    Check "${label}：打字" ($text -eq '你好') "[$text]"
  }
}
function Check-Unchanged($label) {
  Check "${label}：仍使用原来的版本" ($null -eq (Get-Shared)) (Get-Shared)
  Check "${label}：没有留下临时文件" (-not (Test-Path "$data\wanxiang\.new") -and -not (Test-Path "$data\trial") -and -not (Get-ChildItem "$data\download" -ErrorAction SilentlyContinue))
}

Stop-Background; Save-State
try {
  $apiPort = Get-Random -Minimum 20000 -Maximum 40000
  New-Item -ItemType Directory -Force "$work\api", "$work\host" | Out-Null
  [IO.File]::WriteAllText("$work\host\main.go", "package main`nimport `"net/http`"`nfunc main() { panic(http.ListenAndServe(`"127.0.0.1:$apiPort`", http.FileServer(http.Dir(`"api`")))) }")
  & go.exe build -o "$work\files.exe" "$work\host\main.go"; if ($LASTEXITCODE) { throw '编译文件服务失败' }
  $files = [Diagnostics.Process]::Start((New-Object Diagnostics.ProcessStartInfo "$work\files.exe" -Property @{ UseShellExecute = $false; CreateNoWindow = $true; WorkingDirectory = $work }))
  $env:RHYME_WINDOWS_UPDATE_API = "http://127.0.0.1:$apiPort"; Start-Sleep 1

  Write-Host '== 检查更新'
  $same = New-Package 'same.zip' $current {}
  $gram = "$work\api\files\model.gram"; [IO.File]::WriteAllText($gram, 'not a real model')
  Publish 'amzxyz/rime-wanxiang' 'latest' "v$current" 'rime-wanxiang-base.zip' $same
  Publish 'amzxyz/RIME-LMDG' 'tags\LTS' 'LTS' $model $gram
  Check '没有新版本' ((Invoke-Task check).text -eq '已是最新版本')
  Check '没有新版本时不能更新' ((Invoke-Task wanxiang).error -eq '没有新版本')

  Write-Host '== 失败时保留原来的版本'
  $good = New-Package 'good.zip' $next {}
  Publish 'amzxyz/rime-wanxiang' 'latest' "v$next" 'rime-wanxiang-base.zip' $good ('0' * 64)
  Check '发现新版本' ((Invoke-Task check).text -eq '有新版本')
  $result = Invoke-Task wanxiang
  Check '校验值不符' ($result.error -like '*校验失败*') ($result | ConvertTo-Json -Compress); Check-Unchanged '校验值不符'
  $bad = New-Package 'bad.zip' $next { param($folder) Set-Content "$folder\wanxiang.schema.yaml" 'a: [1, 2' }
  Publish 'amzxyz/rime-wanxiang' 'latest' "v$next" 'rime-wanxiang-base.zip' $bad; Invoke-Task check | Out-Null
  $result = Invoke-Task wanxiang
  Check '无法输入的版本' ($result.error -like '新版本试运行失败*') ($result | ConvertTo-Json -Compress); Check-Unchanged '无法输入的版本'
  $renamed = New-Package 'renamed.zip' $next { param($folder) $file = "$folder\wanxiang.schema.yaml"; [IO.File]::WriteAllText($file, [IO.File]::ReadAllText($file).Replace('user_predict:', 'user_predict_x:')) }
  Publish 'amzxyz/rime-wanxiang' 'latest' "v$next" 'rime-wanxiang-base.zip' $renamed; Invoke-Task check | Out-Null
  $result = Invoke-Task wanxiang
  Check '缺少配置的版本' ($result.error -like '*user_predict/max_context_length*') ($result | ConvertTo-Json -Compress); Check-Unchanged '缺少配置的版本'
  Check-Typing '更新失败后'

  Write-Host '== 更新和退回'
  Publish 'amzxyz/rime-wanxiang' 'latest' "v$next" 'rime-wanxiang-base.zip' $good; Invoke-Task check | Out-Null
  $result = Invoke-Task wanxiang
  Check '更新' ($result.text -eq "万象已更新到 $next") ($result | ConvertTo-Json -Compress)
  Check '经过试运行' ($steps -contains '正在试运行新版本') ($steps -join ' > ')
  Check '切换目录' ((Get-Shared) -eq "$data\wanxiang\$next") (Get-Shared)
  Check '保留我们的样式和插件' ((Get-FileHash "$data\wanxiang\$next\weasel.yaml").Hash -eq (Get-FileHash "$install\data\weasel.yaml").Hash -and (Test-Path "$data\wanxiang\$next\plugins\smart_english\plugin.json"))
  Check-Typing '更新后'
  $result = Invoke-Task revert
  Check '退回' ($result.text -like "已退回到万象 $current*") ($result | ConvertTo-Json -Compress)
  Check '使用随程序安装的版本' ($null -eq (Get-Shared)) (Get-Shared)
  Check '不再自动更新' (Test-Path "$data\wanxiang\pinned")
  Check-Typing '退回后'
  Check '重新更新' ((Invoke-Task wanxiang).text -eq "万象已更新到 $next")
  Check '取消固定版本' (-not (Test-Path "$data\wanxiang\pinned"))

  Write-Host '== 安装程序'
  function Install { $process = [Diagnostics.Process]::Start($Ours, '/S'); if (-not $process.WaitForExit(240000)) { throw '安装超时' }; Start-Sleep 5; $process.ExitCode }
  Set-Content "$data\wanxiang\$next\lua\smart_english.lua" 'old'
  Check '覆盖安装' ((Install) -eq 0); Stop-Background
  Check '继续使用单独更新的版本' ((Get-Shared) -eq "$data\wanxiang\$next") (Get-Shared)
  Check '更新其中的插件' ((Get-FileHash "$data\wanxiang\$next\lua\smart_english.lua").Hash -eq (Get-FileHash "$install\data\lua\smart_english.lua").Hash)
  [IO.File]::WriteAllText("$data\wanxiang\$next\version.txt", 'v1.0.0')
  Check '再次安装' ((Install) -eq 0); Stop-Background
  Check '自带的较新时改用自带的' ($null -eq (Get-Shared)) (Get-Shared)
  Check-Typing '安装后'

  Write-Host '== 语法模型'
  # 内容不是真正的模型，librime 会忽略它。
  $result = Invoke-Task model
  Check '安装' ($result.text -eq '语法模型已启用') ($result | ConvertTo-Json -Compress)
  Check '文件正确' ([IO.File]::ReadAllText("$data\user\$model") -eq 'not a real model')
  Check-Typing '安装模型后'
  $result = Invoke-Task remove-model
  Check '删除' ($result.text -eq '语法模型已删除' -and -not (Test-Path "$data\user\$model")) ($result | ConvertTo-Json -Compress)

  Write-Host '== 无法连接'
  Stop-Process -Id $files.Id -Force; Start-Sleep 1
  Check '提示原因' ((Invoke-Task check).error -like '无法连接 GitHub*')
} finally {
  if ($files -and -not $files.HasExited) { Stop-Process -Id $files.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item Env:RHYME_WINDOWS_UPDATE_API -ErrorAction SilentlyContinue
  Stop-Background; Restore-State
  Start-Process -Wait "$install\RimeWindowsDeployer.exe" '/deploy'
  Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
  Start-Process $program '--background'
}
Write-Host "结果：$script:failures 项失败"
exit $script:failures
