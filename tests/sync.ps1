# 用真实的服务端测试词库、万象设置和剪贴板同步，以及从小狼毫导入。需要已安装，在登录的桌面中运行，结束后恢复原来的配置。
# 词库、配置和同步设置会先备份，结束后恢复。会改变系统剪贴板。
param([string]$Captures = "$PSScriptRoot\..\captures")
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
. "$PSScriptRoot\desktop.ps1"
. "$PSScriptRoot\service.ps1"
$client = New-Object Net.Http.HttpClient
function Send-File($path, $text) {
  $response = $client.PutAsync("http://127.0.0.1:$port/Rime/sync/$path", (New-Object Net.Http.ByteArrayContent (, [Text.Encoding]::UTF8.GetBytes($text)))).Result
  if (-not $response.IsSuccessStatusCode) { throw "上传 $path 失败：$($response.StatusCode)" }
}
function New-Folder($path) { $client.SendAsync((New-Object Net.Http.HttpRequestMessage ([Net.Http.HttpMethod]'MKCOL'), "http://127.0.0.1:$port/Rime/sync/$path/")).Result | Out-Null }
function Read-Server($path) { $file = "$work\data\files\Rime\sync\$path"; if (Test-Path $file) { [IO.File]::ReadAllText($file) } }
function Set-Preference($values) {
  $json = [IO.File]::ReadAllText("$data\settings.json") | ConvertFrom-Json
  foreach ($key in $values.Keys) { $json.$key = $values[$key] }
  [IO.File]::WriteAllText("$data\settings.json", ($json | ConvertTo-Json))
}
function Get-Values { $file = "$data\user\wanxiang.custom.yaml"; if (Test-Path $file) { [IO.File]::ReadAllText($file) } else { '' } }
function Snapshot-Text($name, $device, $lines) { (@('# Rime user dictionary', "#@/db_name`t$name", "#@/db_type`tuserdb", "#@/rime_version`t1.19.2", "#@/tick`t500", "#@/user_id`t$device") + $lines + '') -join "`n" }
# 其他程序可能正在使用剪贴板。
function Read-Clipboard { foreach ($i in 1..20) { try { return [Windows.Forms.Clipboard]::GetText() } catch { Start-Sleep -Milliseconds 50 } } }
function Write-Clipboard($content) { foreach ($i in 1..20) { try { [Windows.Forms.Clipboard]::SetDataObject($content, $true); return } catch { Start-Sleep -Milliseconds 50 } }; throw '剪贴板一直被占用' }
function Wait-For($seconds, $condition) { foreach ($i in 1..($seconds * 10)) { if (& $condition) { return $true }; Start-Sleep -Milliseconds 100 }; $false }

Stop-Background; Save-State
$weasel = "$env:APPDATA\Rime"
try {
  Start-Server
  $client.DefaultRequestHeaders.Authorization = New-Object Net.Http.Headers.AuthenticationHeaderValue 'Basic', ([Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes("rime:$password")))
  $device = ([regex]::Match([IO.File]::ReadAllText("$data\user\installation.yaml"), 'installation_id: "?([^"\r\n]+)')).Groups[1].Value

  Write-Host '== 连接'
  Check '还没有设置服务器时提示' ((Invoke-Task sync).error -eq '还没有设置服务器')
  Remove-Item "$data\last-sync.json" -ErrorAction SilentlyContinue
  Check '密码错误时提示' ((Connect-Server 'wrong-password').error -like '*用户名或密码错误*')
  Check '密码错误时不保存' (-not (Test-Path "$data\settings.json"))
  Check '连接' ($null -eq (Connect-Server).error)
  Check '密码加密保存' (-not (Select-String -Path "$data\settings.json" -SimpleMatch $password -Quiet))
  Check '日志中没有密码' (-not (Select-String -Path "$data\logs\*.log" -SimpleMatch $password -Quiet))

  Write-Host '== 词库'
  $result = Invoke-Task sync
  Check '首次同步' ($result.text -like '下载 0 个词库，上传 * 个词库') ($result | ConvertTo-Json -Compress)
  Check '上传到本机的目录' ((Read-Server "$device\wanxiang.userdb.txt") -like '*#@/db_name*')
  New-Folder 'other'
  Send-File 'other/wanxiang.userdb.txt' (Snapshot-Text 'wanxiang' 'other' "cè shì cí `t侧拭辞`tc=90 d=90 t=500")
  $result = Invoke-Task sync
  Check '下载其他设备的词库' ($result.text -like '下载 1 个词库*') ($result | ConvertTo-Json -Compress)
  Check '合并后上传' ((Read-Server "$device\wanxiang.userdb.txt") -like '*侧拭辞*')
  $files = @{}; Get-ChildItem "$work\data\files\Rime\sync\$device" -File | ForEach-Object { $files[$_.Name] = [IO.File]::ReadAllText($_.FullName) }
  $result = Invoke-Task sync
  $changed = Get-ChildItem "$work\data\files\Rime\sync\$device" -File | Where-Object { $files[$_.Name] -ne [IO.File]::ReadAllText($_.FullName) } | ForEach-Object { $name = $_.Name; (Compare-Object ($files[$name] -split "`n") ([IO.File]::ReadAllText($_.FullName) -split "`n") | Select-Object -First 4 | ForEach-Object { "$name $($_.SideIndicator) $($_.InputObject)" }) }
  Check '没有变化时不传输' ($result.text -eq '下载 0 个词库，上传 0 个词库') "$($result | ConvertTo-Json -Compress) $($changed -join ' | ')"
  Check '其他设备的文件没有变化' ((Read-Server 'other\wanxiang.userdb.txt') -eq (Snapshot-Text 'wanxiang' 'other' "cè shì cí `t侧拭辞`tc=90 d=90 t=500"))
  With-Target 64 $tips.ours {
    param($id, $output)
    Type-Letters 'ceshici'; Start-Sleep -Milliseconds 700; Press 0x20
    $text = Read-Text $output
    Check '打字时用上其他设备的词频' ($text -eq '侧拭辞') "[$text]"
  }

  Write-Host '== 打字时中断'
  # 增加合并的内容，保证中断时还没有结束。
  $many = foreach ($i in 1..60000) { "cè shì $(-join (1, 26, 676, 17576 | ForEach-Object { [char][int](97 + [Math]::Floor($i / $_) % 26) })) `t测$i`tc=1 d=0.1 t=500" }
  Send-File 'other/en.userdb.txt' (Snapshot-Text 'en' 'other' $many)
  With-Target 64 $tips.ours {
    param($id, $output)
    $start = New-Object Diagnostics.ProcessStartInfo $program, '--run sync' -Property @{ UseShellExecute = $false; CreateNoWindow = $true; RedirectStandardOutput = $true; StandardOutputEncoding = [Text.Encoding]::UTF8 }
    $process = [Diagnostics.Process]::Start($start)
    while ($line = $process.StandardOutput.ReadLine()) { if ($line -like '*正在合并*') { break } }
    Wait-For 10 { Get-Process RimeWindowsDeployer -ErrorAction SilentlyContinue } | Out-Null
    Start-Sleep -Milliseconds 150
    Type-Letters 'x'
    $last = $process.StandardOutput.ReadToEnd(); $process.WaitForExit()
    Check '打字后推迟' ($last -like '*正在打字*') $last
    Check '部署程序已结束' (-not (Get-Process RimeWindowsDeployer -ErrorAction SilentlyContinue))
    Press 0x1B; Start-Sleep 1
    Type-Letters 'nihao'; Start-Sleep -Milliseconds 700; Press 0x20
    $text = Read-Text $output
    Check '中断后能继续打字' ($text -like '*你好') "[$text]"
  }
  Check '没有留下临时词库' (-not (Test-Path "$data\user\.temp.userdb"))
  Check '推迟不算失败' (-not ([IO.File]::ReadAllText("$data\last-sync.json") | ConvertFrom-Json).isFailure)
  Check '下次同步补上' ((Invoke-Task sync).text -like '*上传 * 个词库')

  Write-Host '== 万象设置'
  Send-File 'other/wanxiang-settings.json' '{"version":1,"items":{"correction":{"value":"true","time":1000},"page_size":{"value":"7","time":1000},"emoji":{"value":"true","time":1000}}}'
  $before = Get-Values
  Invoke-Task sync | Out-Null
  Check '默认不同步设置' ((Get-Values) -eq $before)
  Set-Preference @{ syncsSettings = $true }
  $result = Invoke-Task sync
  Check '首次以服务器为准' ($result.text -like '*更新 3 项设置') ($result | ConvertTo-Json -Compress)
  Check '写入补丁' ((Get-Values) -match 'enable_correction: true' -and (Get-Values) -match 'page_size: 7')
  Check '写入状态面板的开关' ([IO.File]::ReadAllText("$data\user\user.yaml") -match 'emoji: true')
  # 服务器上没有的项由本机补上，时间是小于 1000 的序号，不会盖过其他设备真正的修改。
  $uploaded = (Read-Server "$device\wanxiang-settings.json" | ConvertFrom-Json).items
  Check '补上的初始值不算修改' ($uploaded.english_spacing.time -ge 1 -and $uploaded.english_spacing.time -lt 1000) ($uploaded | ConvertTo-Json -Compress)
  [IO.File]::WriteAllText("$data\user\wanxiang.custom.yaml", ((Get-Values) -replace 'page_size: 7', 'page_size: 5'))
  Invoke-Task sync | Out-Null
  $uploaded = (Read-Server "$device\wanxiang-settings.json" | ConvertFrom-Json).items
  Check '上传本机的修改' ($uploaded.page_size.value -eq '5' -and $uploaded.page_size.time -gt 1000) ($uploaded | ConvertTo-Json -Compress)

  Write-Host '== 剪贴板'
  Write-Clipboard '打开之前复制的内容'
  Set-Preference @{ syncsClipboard = $true; autoSync = $false }
  $background = [Diagnostics.Process]::Start((New-Object Diagnostics.ProcessStartInfo $program, '--background' -Property @{ UseShellExecute = $false }))
  Start-Sleep 6
  Check '不上传打开之前复制的内容' ($null -eq (Read-Server 'clipboard.txt'))
  Write-Clipboard "第一行`r`n第二行"
  Check '上传' (Wait-For 10 { (Read-Server 'clipboard.txt') -eq "第一行`n第二行" }) (Read-Server 'clipboard.txt')
  $timer = [Diagnostics.Stopwatch]::StartNew()
  Send-File 'clipboard.txt' "来自手机`n第二行"
  Check '取回' (Wait-For 10 { (Read-Clipboard) -eq "来自手机`r`n第二行" }) ((Read-Clipboard))
  Write-Host "      用时 $($timer.ElapsedMilliseconds) 毫秒"
  Write-Clipboard '取回后在电脑上复制'
  Check '取回后再次上传' (Wait-For 10 { (Read-Server 'clipboard.txt') -eq '取回后在电脑上复制' }) (Read-Server 'clipboard.txt')
  Send-File 'clipboard.txt' "来自手机`n第二行"
  Check '再次取回' (Wait-For 10 { (Read-Clipboard) -eq "来自手机`r`n第二行" }) ((Read-Clipboard))
  $secret = New-Object Windows.Forms.DataObject
  $secret.SetText('保密的内容'); $secret.SetData('ExcludeClipboardContentFromMonitorProcessing', (New-Object IO.MemoryStream (, [byte[]](1, 0, 0, 0))))
  Write-Clipboard $secret; Start-Sleep 3
  Check '不上传标记为保密的内容' ((Read-Server 'clipboard.txt') -eq "来自手机`n第二行")
  Check '日志中没有剪贴板内容' (-not (Select-String -Path "$data\logs\*.log" -Pattern '第一行|来自手机|保密的内容' -Encoding UTF8 -Quiet))
  Set-Preference @{ syncsClipboard = $false }; Start-Sleep 4
  Write-Clipboard '关闭之后复制的内容'; Start-Sleep 3
  Check '关闭后不上传' ((Read-Server 'clipboard.txt') -eq "来自手机`n第二行")
  Check '关闭后删除状态' (-not (Test-Path "$data\clipboard-state.json"))
  Check '后台程序只运行一个' ([Diagnostics.Process]::Start((New-Object Diagnostics.ProcessStartInfo $program, '--background' -Property @{ UseShellExecute = $false })).WaitForExit(5000))
  Stop-Process -Id $background.Id -Force

  Write-Host '== 服务器停止'
  Stop-Process -Id $server.Id -Force; Start-Sleep 1
  Check '无法连接时提示' ((Invoke-Task sync).error -like '*无法连接服务器*')
  Check '记录失败' ([IO.File]::ReadAllText("$data\last-sync.json") | ConvertFrom-Json).isFailure

  Write-Host '== 从小狼毫导入'
  $installation = [IO.File]::ReadAllText("$weasel\installation.yaml")
  $id = ([regex]::Match($installation, 'installation_id: "?([^"\r\n]+)')).Groups[1].Value
  $custom = [regex]::Match($installation, '(?m)^sync_dir: "?([^"\r\n]+)').Groups[1].Value
  $folder = "$(if ($custom) { $custom } else { "$weasel\sync" })\$id"
  $existed = Test-Path "$folder\wanxiang.userdb.txt"
  if ($existed) { Write-Host '      小狼毫已有快照，直接导入' } else {
    Check '没有快照时提示' ((Invoke-Task import).error -like '*没有找到小狼毫导出的词库快照*')
    New-Item -ItemType Directory -Force $folder | Out-Null
    [IO.File]::WriteAllText("$folder\wanxiang.userdb.txt", (Snapshot-Text 'wanxiang' $id "dǎo rù cí `t捣褥祠`tc=90 d=90 t=500"))
  }
  $result = Invoke-Task import
  Check '导入' ($result.text -like '已导入 1 个词库*') ($result | ConvertTo-Json -Compress)
  if (-not $existed) {
    Remove-Item "$folder\wanxiang.userdb.txt"
    With-Target 64 $tips.ours {
      param($id, $output)
      Type-Letters 'daoruci'; Start-Sleep -Milliseconds 700; Press 0x20
      $text = Read-Text $output
      Check '打字时用上小狼毫的词频' ($text -eq '捣褥祠') "[$text]"
    }
  }
  Check '没有留下导入的文件' (-not (Test-Path "$data\user\sync\import"))
} finally {
  if ($server -and -not $server.HasExited) { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue }
  Stop-Background
  Restore-State
  Start-Process -Wait "$install\RimeWindowsDeployer.exe" '/deploy'
  Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
  Start-Process $program '--background'
}
Write-Host "结果：$script:failures 项失败"
exit $script:failures
