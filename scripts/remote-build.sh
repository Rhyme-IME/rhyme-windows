#!/bin/bash
# 在 Mac 上运行：把源码送到 Windows 开发机并编译，参数原样传给 build.ps1。
# 保留文件的修改时间，所以只重新编译改过的文件。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
host=${RIME_WINDOWS_HOST:-win11-dev}
cd "$root"
# macOS 的扩展属性会变成多余的 ._ 文件。
COPYFILE_DISABLE=1 tar --no-xattrs --exclude .git --exclude .DS_Store --exclude ./build --exclude ./dist --exclude node_modules -cf - . |
  ssh -o BatchMode=yes "$host" 'tar -xf - -C Projects\rime-windows'
ssh -o BatchMode=yes -o ServerAliveInterval=30 "$host" "powershell -NoProfile -ExecutionPolicy Bypass -File Projects\\rime-windows\\scripts\\build.ps1 $*"
