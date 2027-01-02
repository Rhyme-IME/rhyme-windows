# 韵

韵（Rhyme）是 Windows 11 输入法：小狼毫分支 + [万象拼音](https://github.com/amzxyz/rime-wanxiang)标准版。可与原版小狼毫同时安装。

还没有发布安装包，需要自行编译。设计和待验证的项目见 [docs/plan.md](docs/plan.md)。

- 候选窗复刻 Windows 11 微软拼音，跟随系统深浅色。
- 在图形界面中修改设置，不需要改配置文件。
- 通过 [rhyme-webdav](https://github.com/Rhyme-IME/rhyme-webdav) 与其他设备同步词库、万象设置和剪贴板，可导入小狼毫的词频和设置。
- 在界面中更新万象和语法模型，新版本试运行通过后才切换，可退回上一个版本。

## 编译

在 Windows 11 x64 上，用管理员身份的 PowerShell 运行：

```powershell
git clone --recursive https://github.com/Rhyme-IME/rhyme-windows.git
cd rhyme-windows
powershell -ExecutionPolicy Bypass -File scripts\setup-dev.ps1   # 安装编译工具，只需一次
powershell -ExecutionPolicy Bypass -File scripts\build.ps1       # 生成 dist\rhyme-windows-*.exe
```

安装包没有签名，运行时 Windows 可能会警告。

## 许可

GPL-3.0，与[小狼毫](https://github.com/rime/weasel)相同。librime 为 BSD-3-Clause，万象拼音为 CC BY 4.0。

“中”“英”图标取自 Windows 自带的微软拼音，归微软所有，不在 GPL-3.0 许可范围内。“韵”图标的字形取自微软雅黑，同样归微软所有。
