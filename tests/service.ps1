# 同步和更新测试的公共函数，由其他测试引入。用真实的 rhyme-webdav 服务端，数据在临时目录，不连接用户的服务器。
Add-Type -AssemblyName System.Net.Http
$install = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\rime-windows').WeaselRoot
$program = "$install\RimeWindowsSettings.exe"
$data = "$env:LOCALAPPDATA\rime-windows"
$work = "$env:TEMP\rime-service-test"
$model = 'wanxiang-lts-zh-hans.gram'

function Stop-Background {
  Get-CimInstance Win32_Process -Filter "Name='RimeWindowsSettings.exe'" | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 500
}
# 执行一项操作，返回最后一行输出。$script:steps 是经过的步骤。
function Invoke-Task($name, $content = '') {
  $start = New-Object Diagnostics.ProcessStartInfo $program, "--run $name" -Property @{ UseShellExecute = $false; CreateNoWindow = $true; RedirectStandardInput = $true; RedirectStandardOutput = $true; StandardOutputEncoding = [Text.Encoding]::UTF8 }
  $process = [Diagnostics.Process]::Start($start)
  $bytes = [Text.Encoding]::UTF8.GetBytes($content)
  $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length); $process.StandardInput.Close()
  $lines = @($process.StandardOutput.ReadToEnd() -split "`n" | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
  $process.WaitForExit()
  $script:steps = @($lines | Where-Object step | ForEach-Object step)
  $lines[-1]
}
function Start-Server {
  New-Item -ItemType Directory -Force "$work\data" | Out-Null
  Push-Location "$PSScriptRoot\..\app"
  try { & go.exe build -o "$work\server.exe" github.com/Rhyme-IME/rhyme-webdav/cmd/server; if ($LASTEXITCODE) { throw '编译服务端失败' } } finally { Pop-Location }
  $script:port = Get-Random -Minimum 20000 -Maximum 40000
  $script:password = [guid]::NewGuid().ToString('N')
  $start = New-Object Diagnostics.ProcessStartInfo "$work\server.exe" -Property @{ UseShellExecute = $false; CreateNoWindow = $true }
  $start.EnvironmentVariables['LISTEN_ADDR'] = "127.0.0.1:$port"; $start.EnvironmentVariables['DATA_DIR'] = "$work\data"
  $start.EnvironmentVariables['DAV_USERNAME'] = 'rime'; $start.EnvironmentVariables['DAV_PASSWORD'] = $password
  $script:server = [Diagnostics.Process]::Start($start)
  foreach ($i in 1..50) { try { Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$port/.healthz" | Out-Null; return } catch { Start-Sleep -Milliseconds 100 } }
  throw '服务端没有启动'
}
# 词库被输入法占用，复制和恢复时要先退出。
function Stop-Engine {
  [Diagnostics.Process]::Start("$install\RimeWindowsServer.exe", '/quit').WaitForExit(10000) | Out-Null
  foreach ($i in 1..50) { if (-not (Get-Process RimeWindowsServer, RimeWindowsDeployer -ErrorAction SilentlyContinue)) { return }; Start-Sleep -Milliseconds 100 }
  throw '输入法没有退出'
}
function Start-Engine { Start-Process "$install\RimeWindowsServer.exe" -WorkingDirectory $install; Start-Sleep 2 }
# 保存用户的词库、同步设置和状态，结束后恢复。
$stateFiles = 'settings.json', 'sync-state.json', 'settings-state.json', 'last-sync.json', 'device-name.txt', 'clipboard-state.json', 'clipboard-problem.txt', 'updates.json', 'model.sha256'
function Save-State {
  if (Test-Path $work) { Remove-Item -Recurse -Force $work }
  New-Item -ItemType Directory -Force "$work\state", "$work\user" | Out-Null
  foreach ($name in $stateFiles) { if (Test-Path "$data\$name") { Move-Item "$data\$name" "$work\state\$name" } }
  Stop-Engine
  Copy-Item "$data\user\*.yaml" "$work\user"
  Get-ChildItem "$data\user" -Directory | Where-Object { $_.Name -like '*.userdb' -or $_.Name -eq 'sync' } | Copy-Item -Destination "$work\user" -Recurse
  $script:shared = (Get-ItemProperty 'HKCU:\Software\rime-windows').SharedDataDir
  if (Test-Path "$data\wanxiang") { Move-Item "$data\wanxiang" "$work\wanxiang" }
  # 语法模型很大，只改名，不复制。
  if (Test-Path "$data\user\$model") { Move-Item "$data\user\$model" "$data\$model.saved" }
  Start-Engine
}
function Restore-State {
  foreach ($name in $stateFiles) { Remove-Item "$data\$name" -ErrorAction SilentlyContinue; if (Test-Path "$work\state\$name") { Move-Item "$work\state\$name" "$data\$name" } }
  # 没有备份时不能删除词库。
  if (-not (Test-Path "$work\user\wanxiang.userdb")) { Write-Host '没有词库的备份，不恢复'; return }
  Stop-Engine
  Get-ChildItem "$data\user" -Directory | Where-Object { $_.Name -like '*.userdb' -or $_.Name -eq 'sync' } | Remove-Item -Recurse -Force
  Remove-Item "$data\user\*.custom.yaml"
  Copy-Item "$work\user\*" "$data\user" -Recurse -Force
  Remove-Item "$data\user\$model" -ErrorAction SilentlyContinue
  if (Test-Path "$data\$model.saved") { Move-Item "$data\$model.saved" "$data\user\$model" }
  Remove-Item -Recurse -Force "$data\wanxiang", "$data\download" -ErrorAction SilentlyContinue
  if (Test-Path "$work\wanxiang") { Move-Item "$work\wanxiang" "$data\wanxiang" }
  if ($shared) { Set-ItemProperty 'HKCU:\Software\rime-windows' SharedDataDir $shared } else { Remove-ItemProperty 'HKCU:\Software\rime-windows' SharedDataDir -ErrorAction SilentlyContinue }
  Start-Engine
}
function Connect-Server($secret = $password) { Invoke-Task connect (@{ server = "http://127.0.0.1:$port"; username = 'rime'; password = $secret; directory = 'Rime/sync' } | ConvertTo-Json -Compress) }
