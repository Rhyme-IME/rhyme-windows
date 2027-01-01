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
scripts/remote-desktop.sh 'tests\appearance.ps1' -Name ours
```

改了外观时，再用 `-Name microsoft` 和 `-Dark` 各截一次，与微软拼音对照。截图在开发机的 `captures` 中。

测试会安装和卸载输入法、向桌面发送按键，只在开发虚拟机上运行。`coexist.ps1` 结束后两个输入法都已安装，后面两个测试需要这个状态。

## 约定

- 小狼毫分支只放必须改在输入法里的内容。不做格式化、搬目录和批量改名，否则以后合并上游时冲突会变多。
- 产品身份集中在 `include/WeaselConstants.h` 和 `include/WeaselIPC.h`，GUID 在 `WeaselTSF/Globals.cpp` 和 `WeaselSetup/imesetup.cpp` 各有一份，要同时修改。合并上游后，检查有没有新增写死的 `Software\Rime`、`weasel.dll` 或 `WeaselServer.exe`。
- `WEASEL_CODE_NAME` 保持 `Weasel`：万象的脚本用它判断前端。
- 不给 `UIStyle` 加字段，也不改进程间的消息格式：已打开的程序仍在用旧 DLL，格式对不上时会在用户的程序里弹出错误。
- 工程文件的输出名称不改，由安装程序改名。
- 不使用小狼毫自带的 `output/install.nsi`，它会删除原版的注册表和启动项。
- 候选窗由各个程序里的 DLL 绘制，改了绘制代码后，要重新启动测试用的程序。
- 仿微软拼音的候选窗在 `WeaselUI/NativeLayout.*` 和 `NativePanel.cpp`，尺寸从截图量得。启用条件见 `IsNativeLayout`，不满足时使用原版的布局和绘制。
- 中英提示由服务端的窗口显示，按它所在位置的屏幕亮度选择黑或白。只在内存中计算，不保存画面。显示期间要重复判断：新打开的窗口可能还没有画完。
- 大写锁定不直接转发给 librime，由 `_DeferCapsLock` 等到打字时再补发：两端状态不同时，RustDesk 会在每个按键前后各按一次大写锁定，而 librime 每次收到都会清空未上屏的内容。
- 任务栏不会为第三方输入法的图标换色，所以黑白各有一套。“中”“英”随主题切换；“拼”由系统从注册信息读取，只在安装时按任务栏的深浅色选择。
- `LanguageProfile` 的图标序号是 DLL 中的顺序，不是资源编号，在 `WeaselTSF.rc` 中增减图标时要检查 `TEXTSERVICE_ICON_INDEX_DARK`。
- PowerShell 脚本必须带 BOM，否则 Windows PowerShell 会把中文读成乱码。
- ssh 的会话没有桌面，涉及窗口、输入和截图的操作用 `remote-desktop.sh`。发送按键前要确认前台是测试窗口。
