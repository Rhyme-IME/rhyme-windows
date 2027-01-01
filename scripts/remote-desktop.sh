#!/bin/bash
# 在 Mac 上运行：在 Windows 开发机已登录的桌面中运行一个 PowerShell 脚本，并显示输出。
# ssh 的会话没有桌面，输入法、窗口和截图都要用这个方式。用法：remote-desktop.sh <脚本> [参数...]
set -euo pipefail
host=${RIME_WINDOWS_HOST:-win11-dev}
script=$1; shift
runner=$(mktemp)
trap 'rm -f "$runner"' EXIT
cat > "$runner" <<PS
\$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
\$root = "\$env:USERPROFILE\\Projects\\rime-windows"
\$log = "\$env:TEMP\\rime-desktop.log"; \$done = "\$env:TEMP\\rime-desktop.done"
Remove-Item \$log, \$done -ErrorAction SilentlyContinue
\$command = "Set-Location '\$root'; & { try { & '.\\$script' $* } catch { \`\$_; \`\$_.ScriptStackTrace; \`\$global:LASTEXITCODE = 1 } } *>&1 | Out-File -Encoding utf8 '\$log'; Set-Content '\$done' \`\$LASTEXITCODE"
\$encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes(\$command))
\$action = New-ScheduledTaskAction -Execute powershell.exe -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand \$encoded"
\$principal = New-ScheduledTaskPrincipal -UserId (whoami) -LogonType Interactive -RunLevel Highest
Register-ScheduledTask -TaskName rime-desktop -Action \$action -Principal \$principal -Force | Out-Null
Start-ScheduledTask rime-desktop
\$deadline = (Get-Date).AddSeconds(${RIME_DESKTOP_TIMEOUT:-1200})
while (-not (Test-Path \$done) -and (Get-Date) -lt \$deadline) { Start-Sleep -Milliseconds 500 }
Get-Content \$log -Encoding UTF8 -ErrorAction SilentlyContinue
\$code = if (Test-Path \$done) { [int]"0\$(Get-Content \$done)" } else { Stop-ScheduledTask rime-desktop; Write-Output '超时'; 124 }
Unregister-ScheduledTask rime-desktop -Confirm:\$false
exit \$code
PS
ssh -o BatchMode=yes -o ServerAliveInterval=30 "$host" "powershell -NoProfile -EncodedCommand $(iconv -f utf-8 -t UTF-16LE "$runner" | base64 | tr -d '\n')" 2> /dev/null
