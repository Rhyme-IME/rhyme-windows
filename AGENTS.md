# rime-windows

Windows 输入法。方案和进度见 `docs/plan.md`。

## 目录

- `vendor/weasel`：小狼毫的分支（`Sor85/weasel` 的 `product` 分支），Git 子模块。
- `resources`：覆盖到万象目录中的文件，目前只有候选窗样式。
- `packaging/install.nsi`：安装程序。
- `scripts`：`setup-dev.ps1` 安装编译工具，`build.ps1` 编译并打包。`remote-*.sh` 在 Mac 上运行，操作 Windows 开发机（默认 `win11-dev`）。
- `tests`：在 Windows 上运行的测试。
- `versions.conf`：librime 和万象的版本与校验值。`VERSION`：本产品的版本。

## 验证

在 Mac 上依次运行：

```
scripts/remote-build.sh
scripts/remote-desktop.sh 'tests\coexist.ps1' -Ours '.\dist\rime-windows-0.1.0.exe' -Stock '..\weasel-0.18.0-installer.exe'
scripts/remote-desktop.sh 'tests\shared-data.ps1'
scripts/remote-desktop.sh 'tests\typing.ps1'
```

测试会安装和卸载输入法、向桌面发送按键，只在开发虚拟机上运行。`coexist.ps1` 结束后两个输入法都已安装，后面两个测试需要这个状态。

## 约定

- 小狼毫分支只放必须改在输入法里的内容。不做格式化、搬目录和批量改名，否则以后合并上游时冲突会变多。
- 产品身份集中在 `include/WeaselConstants.h` 和 `include/WeaselIPC.h`，GUID 在 `WeaselTSF/Globals.cpp` 和 `WeaselSetup/imesetup.cpp` 各有一份，要同时修改。合并上游后，检查有没有新增写死的 `Software\Rime`、`weasel.dll` 或 `WeaselServer.exe`。
- `WEASEL_CODE_NAME` 保持 `Weasel`：万象的脚本用它判断前端。
- 不给 `UIStyle` 加字段，也不改进程间的消息格式：已打开的程序仍在用旧 DLL，格式对不上时会在用户的程序里弹出错误。
- 工程文件的输出名称不改，由安装程序改名。
- 不使用小狼毫自带的 `output/install.nsi`，它会删除原版的注册表和启动项。
- 候选窗由各个程序里的 DLL 绘制，改了绘制代码后，要重新启动测试用的程序。
- PowerShell 脚本必须带 BOM，否则 Windows PowerShell 会把中文读成乱码。
- ssh 的会话没有桌面，涉及窗口、输入和截图的操作用 `remote-desktop.sh`。发送按键前要确认前台是测试窗口。
