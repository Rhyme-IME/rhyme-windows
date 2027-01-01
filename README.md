# rime-windows

Windows 11 输入法：小狼毫分支 + [万象拼音](https://github.com/amzxyz/rime-wanxiang)标准版。可与原版小狼毫同时安装。

开发中，还没有发布。目前能用万象打字，设置界面、同步和更新还没有做，进度见 [docs/plan.md](docs/plan.md)。

## 编译

在 Windows 11 x64 上，用管理员身份的 PowerShell 运行：

```powershell
git clone --recursive https://github.com/Sor85/rime-windows.git
cd rime-windows
powershell -ExecutionPolicy Bypass -File scripts\setup-dev.ps1   # 安装编译工具，只需一次
powershell -ExecutionPolicy Bypass -File scripts\build.ps1       # 生成 dist\rime-windows-*.exe
```

安装包没有签名，运行时 Windows 可能会警告。

## 许可

GPL-3.0，与[小狼毫](https://github.com/rime/weasel)相同。librime 为 BSD-3-Clause，万象拼音为 CC BY 4.0。

“中”“英”图标取自 Windows 自带的微软拼音，归微软所有，不在 GPL-3.0 许可范围内。“拼”图标来自 [RimeWinIcon](https://github.com/Sor85/RimeWinIcon)，为 MIT。
