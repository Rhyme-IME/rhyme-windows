# 韵（rhyme-windows）

Windows 输入法，中文名“韵”，英文名 Rhyme。方案和进度见 `docs/plan.md`。

## 目录

- `vendor/weasel`：小狼毫的分支（`Rhyme-IME/rhyme-weasel` 的 `product` 分支），Git 子模块。
- `app`：设置程序（Go + Wails），由托盘和语言栏的“输入法设定”打开；同一个程序带 `--background` 时没有界面，登录时启动，负责自动同步、剪贴板和检查更新。`options` 读写选项，`update` 下载和切换版本，都不依赖 Windows，可在 Mac 上测试；`frontend` 是界面。
- `resources`：覆盖到万象目录中的文件，目前只有候选窗样式。
- 插件：代码在 rhyme-smart-english 仓库，与 iOS、Mac 共用，子模块为 `plugins/smart-english`。`scripts/build.ps1` 把它装到 `data/plugins`（清单）和 `data/lua`（脚本）。
- `packaging/install.nsi`：安装程序。
- `scripts`：`setup-dev.ps1` 安装编译工具，`build.ps1` 编译并打包。`remote-*.sh` 在 Mac 上运行，操作 Windows 开发机（默认 `win11-dev`）。
- `tests`：在 Windows 上运行的测试。`smoke.ps1` 只在 GitHub Actions 中运行。
- `versions.conf`：librime 和万象的版本与校验值。`VERSION`：本产品的版本。

## 验证

在 Mac 上依次运行：

```
scripts/remote-build.sh
scripts/remote-desktop.sh 'tests\coexist.ps1' -Ours '.\dist\rhyme-windows-0.1.0.exe' -Stock '..\weasel-0.18.0-installer.exe'
scripts/remote-desktop.sh 'tests\install-location.ps1' -Ours '.\dist\rhyme-windows-0.1.0.exe'
scripts/remote-desktop.sh 'tests\shared-data.ps1'
scripts/remote-desktop.sh 'tests\pipe.ps1'
scripts/remote-desktop.sh 'tests\typing.ps1'
scripts/remote-desktop.sh 'tests\hint.ps1'
scripts/remote-desktop.sh 'tests\appearance.ps1' -Name ours
scripts/remote-desktop.sh 'tests\settings-apply.ps1'
scripts/remote-desktop.sh 'tests\settings.ps1'
scripts/remote-desktop.sh 'tests\plugins.ps1'
scripts/remote-desktop.sh 'tests\sync.ps1'
scripts/remote-desktop.sh 'tests\update.ps1' -Ours '.\dist\rhyme-windows-0.1.0.exe'
scripts/remote-desktop.sh 'tests\compatibility.ps1'
scripts/remote-desktop.sh 'tests\latency.ps1'
```

改设置程序时，先在 `app` 中运行 `go test ./options ./update && GOOS=windows go vet ./...`，在 `app/frontend` 中运行 `npm run lint && npm run build`。`npm run dev` 可在浏览器中用演示数据查看界面，地址加 `?locked`、`?broken`、`?fail`、`?connected`、`?updates` 或 `?empty` 查看各种状态。

改了外观时，再用 `-Name microsoft` 和 `-Dark` 各截一次，与微软拼音对照；`tests\scale.ps1` 截取不同缩放比例下的效果。截图在开发机的 `captures` 中。

测试会安装和卸载输入法、向桌面发送按键，只在开发虚拟机上运行。`coexist.ps1` 结束后两个输入法都已安装，`typing.ps1` 和 `latency.ps1` 需要这个状态。

## 约定

- 小狼毫分支只放必须改在输入法里的内容。不做格式化、搬目录和批量改名，否则以后合并上游时冲突会变多。
- 产品身份集中在 `include/WeaselConstants.h` 和 `include/WeaselIPC.h`，GUID 在 `WeaselTSF/Globals.cpp` 和 `WeaselSetup/imesetup.cpp` 各有一份，要同时修改。合并上游后，检查有没有新增写死的 `Software\Rime`、`weasel.dll` 或 `WeaselServer.exe`。
- `WEASEL_CODE_NAME` 保持 `Weasel`：万象的脚本用它判断前端。
- 不给 `UIStyle` 加字段，也不改进程间的消息格式：已打开的程序仍在用旧 DLL，格式对不上时会在用户的程序里弹出错误。
- 各程序在界面线程中等待服务端回应，没有时限，服务端漏掉一次回应就会让整个程序卡死。`ConnectNamedPipe` 返回 `ERROR_PIPE_CONNECTED` 时连接有效，不能丢弃；服务端发送时持有全局锁，不能调用 `FlushFileBuffers` 等待对方读取。改了管道代码后运行 `tests/pipe.ps1`，合并上游后也要检查这两处。
- 工程文件的输出名称不改，由安装程序改名。
- 安装位置由用户选择，程序和测试从 32 位注册表视图的 `WeaselRoot` 读取，不写死 `C:\Program Files`。升级时沿用原位置，更换位置时删除原位置的程序。
- 安装程序只按文件表删除文件，不使用 `RMDir /r` 和通配符：安装位置由用户选择，其中可能有用户自己的文件。要安装的文件都由 `build.ps1` 放进 `build/package`，文件表从中生成，不手工维护。
- 不使用小狼毫自带的 `output/install.nsi`，它会删除原版的注册表和启动项。
- 候选窗由各个程序里的 DLL 绘制，改了绘制代码后，要重新启动测试用的程序。
- 仿微软拼音的候选窗在 `WeaselUI/NativeLayout.*` 和 `NativePanel.cpp`，尺寸从截图量得。启用条件见 `IsNativeLayout`，不满足时使用原版的布局和绘制。
- 中英提示由服务端的窗口显示，按它所在位置的屏幕亮度选择黑或白。只在内存中计算，不保存画面。显示期间要重复判断：新打开的窗口可能还没有画完。
- 提示的位置由程序中的 DLL 提供：平时不打字就不更新，所以在 Shift、Ctrl、大写锁定和语言栏切换之前用 `_UpdateHintPosition` 先发一次。其他按键不查询，避免拖慢打字。
- 大写锁定不直接转发给 librime，由 `_DeferCapsLock` 等到打字时再补发，或者停稳 200 毫秒后由 `ApplyCapsLock` 切换并显示提示。服务端的窗口线程只能用 `try_lock` 取得全局锁，等待会与管道线程互相卡住。推迟的原因：两端状态不同时，RustDesk 会在每个按键前后各按一次大写锁定，而 librime 每次收到都会清空未上屏的内容。
- 大写锁定打开时，提示和任务栏都用 `A`（`caps.ico`、`caps_dark.ico`）代替“中”“英”。是否打开由服务端判断（`m_caps_on`，以打字时为准），通过 `status.caps` 告诉各程序，旧的 DLL 会忽略。DLL 不能直接按键盘状态显示：RustDesk 两端状态不同时，键盘停稳后的状态与打字时相反。DLL 在停稳 300 毫秒后用空按键查询，要比服务端的 200 毫秒长；查询不能把大写锁定转发给 librime，否则 Shift 无法切换。
- 开发机上同时装有原版小狼毫，它仍有管道卡死的缺陷，可能卡住资源管理器，使任务栏不再刷新。任务栏截图不对时，先看时钟是否停住，重启 `WeaselServer.exe` 可恢复。
- 任务栏不会为第三方输入法的图标换色，所以黑白各有一套。“中”“英”随主题切换；“韵”由系统从注册信息读取，只在安装时按任务栏的深浅色选择。
- `LanguageProfile` 的图标序号是 DLL 中的顺序，不是资源编号，在 `WeaselTSF.rc` 中增减图标时要检查 `TEXTSERVICE_ICON_INDEX_DARK`。
- PowerShell 脚本必须带 BOM，否则 Windows PowerShell 会把中文读成乱码。
- ssh 的会话没有桌面，涉及窗口、输入和截图的操作用 `remote-desktop.sh`。发送按键前要确认前台是测试窗口。
- 设置界面的页面、选项名称和说明与 rhyme-mac 的 `Sources/SettingsWindow.swift` 一致，修改时两边都要检查。
- 设置窗口是无边框的（`Frameless`），标题栏在 `app/frontend/src/components/titlebar.tsx`。页面顶部可拖动的区域用 `dragRegion`，里面的按钮要加 `noDrag`，否则按住时会拖动窗口。改动后运行 `tests/settings.ps1`，浏览器中无法测试拖动和缩放。
- 设置程序不另存一份选项，直接读写用户目录的配置文件，规则在 rhyme-webdav 的 `settings` 包。无法识别的写法不修改，界面上显示为禁用。
- 插件的选项在 `options/plugins.go`，名称为 `plugin/<插件>/<选项>`，写入 `wanxiang.custom.yaml`，不参与同步。关闭时只写 `enabled: false`，保留过滤器的注册。
- 设置界面和后台程序是两个进程，用 `acquire` 的命名锁协调：`task` 保证只有一项同步或更新，修改配置、合并和部署时还要持有 `engine`。部署程序同时只能运行一个，合并时遇到另一个会弹出提示框。
- 监听剪贴板时不能在收到通知后立即打开它：很多程序分两三次写完一次复制，其间被打开就会复制失败，用户随后的粘贴也会失败。`clipboardWatcher` 等它停止变化 400 毫秒再读，被占用时用定时器重试，不阻塞线程。RustDesk 也会同步剪贴板，另一台设备可能把旧内容再上传一次，所以 10 秒内本机复制过的内容不写回。改动后运行 `clipboard_windows_test.go`：在 Mac 上用 `GOOS=windows go test -c` 编译，通过 ssh 运行。ssh 会话的剪贴板是独立的。
- `tests/sync.ps1` 会改变开发机桌面的剪贴板，开着 RustDesk 时会传到用户的电脑上，运行前先告知用户。
- 同步的规则在 rhyme-webdav 的 `mirror` 和 `settings` 包，不在这里另写。万象设置首次同步以哪台设备为准，在服务端的网页中选择，由 `mirror` 读取。“同步项”页面的列表在 `app/frontend/src/lib/sync-items.ts`，rhyme-webdav 新增设置时要一起加入，由 `options_test.go` 检查。
- 输入法只在启动时读取万象的目录，语法模型在它退出后才能替换，所以切换版本和更换模型都要经过 `restarted`。
- 更新后的万象在用户目录中，候选窗样式和插件要按 `data/overlay.txt` 复制过去。清单由 `build.ps1` 生成，安装程序部署前用 `--prepare` 再同步一次。
- 新版本的万象必须先由 `--trial` 子进程试运行：librime 每个进程只能有一个实例。界面新增依赖的万象配置时，加入 `requiredSettings`。
- 程序内的更新查找名为 `rhyme-windows.exe` 的文件，由发布工作流生成，不能改名。
- 测试中查找设置窗口时用 `$_.MainWindowHandle -ne 0`：后台程序与它同名，而 PowerShell 把空句柄当作真。
- `sync.ps1`、`update.ps1` 和 `latency.ps1` 使用临时的服务端，会备份并恢复开发机上的词库和设置。中途强行结束时，备份在 `%TEMP%\rime-service-test`。
- 读写选项前要先让输入法进入维护状态：在状态面板中切换的开关保存在它的内存里，会话结束时才写入 `user.yaml`，直接写会被覆盖。
- 部署程序总是返回成功，是否出错看 librime 的错误日志，见 `engine.problemLog`。
- `app` 引用 rhyme-webdav 的公共包，先推送那边的提交，再用 `go get` 更新。同时修改两边时，在本机用 `go.work` 引用旁边的目录，它不进入 git。
- 界面上输入法自称“韵”，“万象”只指输入方案和词库。仓库和安装包叫 `rhyme-windows`，安装目录、数据目录、注册表、管道和进程名仍用 `rime-windows`：修改会留下旧的输入法和词库。
- `yun.ico` 的字形取自微软雅黑，黑白各一套，没有底板；`rhyme.ico` 取自 `Rhyme-IME/.github` 的 `logo`，用于安装包和各程序。
- `app/frontend/dist/.gitkeep` 必须保留，否则没有构建界面时 Go 代码无法编译。
- 升级后任务栏和输入法列表可能仍显示旧的名称和图标，是系统的缓存，重新登录或重启资源管理器后更新。
