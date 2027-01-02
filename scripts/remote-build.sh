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
# 同时修改 rhyme-webdav 时，go.work 引用旁边的仓库，要一起送过去。不用时删除开发机上留下的。
if [ -f go.work ]; then
  COPYFILE_DISABLE=1 tar --no-xattrs --exclude .git --exclude .DS_Store --exclude '.env*' --exclude node_modules --exclude rhyme-webdav/dist -C .. -cf - rhyme-webdav |
    ssh -o BatchMode=yes "$host" 'tar -xf - -C Projects'
else
  ssh -o BatchMode=yes "$host" 'if exist Projects\rime-windows\go.work del Projects\rime-windows\go.work*'
fi
ssh -o BatchMode=yes -o ServerAliveInterval=30 "$host" "powershell -NoProfile -ExecutionPolicy Bypass -File Projects\\rime-windows\\scripts\\build.ps1 $*"
