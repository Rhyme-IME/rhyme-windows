package main

import (
	"errors"
	"fmt"
	"log/slog"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/Rhyme-IME/rhyme-webdav/weasel"
	"github.com/Rhyme-IME/rhyme-windows/app/options"
	"golang.org/x/sys/windows/registry"
)

// 与 WeaselConstants.h、WeaselIPC.h 一致。
const (
	pipeName     = "RimeWindowsNamedPipe"
	deployerName = "RimeWindowsDeployer.exe"
	modelName    = "wanxiang-lts-zh-hans.gram"
)

// engine 是本机安装的输入法。
type engine struct {
	root  string
	home  string
	paths options.Paths
}

func findEngine() (engine, error) {
	// 安装工具是 32 位的，写在 32 位视图中。
	root := readRegistry(registry.LOCAL_MACHINE, "WeaselRoot", registry.WOW64_32KEY)
	if _, err := os.Stat(filepath.Join(root, deployerName)); root == "" || err != nil {
		return engine{}, errors.New("没有找到输入法，需要重新安装")
	}
	local, err := os.UserCacheDir()
	if err != nil {
		return engine{}, err
	}
	result := engine{root: root, home: filepath.Join(local, "rime-windows")}
	if result.paths.User = readRegistry(registry.CURRENT_USER, "RimeUserDir", 0); result.paths.User == "" {
		result.paths.User = filepath.Join(result.home, "user")
	}
	// 与 WeaselSharedDataPath 相同：设置的目录不存在时使用随包的万象。
	result.paths.Shared = readRegistry(registry.CURRENT_USER, "SharedDataDir", 0)
	if info, err := os.Stat(result.paths.Shared); err != nil || !info.IsDir() {
		result.paths.Shared = filepath.Join(root, "data")
	}
	return result, os.MkdirAll(result.paths.User, 0o755)
}

func (e engine) logPath() string { return filepath.Join(e.home, "logs", "settings.log") }

// backgroundLogPath 与界面的分开：后台程序一直打开着它，界面无法换新文件。
func (e engine) backgroundLogPath() string { return filepath.Join(e.home, "logs", "background.log") }

// wanxiangVersion 返回正在使用的万象版本。
func (e engine) wanxiangVersion() string {
	data, _ := os.ReadFile(filepath.Join(e.paths.Shared, "version.txt"))
	return strings.TrimPrefix(strings.TrimSpace(string(data)), "v")
}

func (e engine) hasModel() bool {
	for _, directory := range []string{e.paths.User, e.paths.Shared} {
		if _, err := os.Stat(filepath.Join(directory, modelName)); err == nil {
			return true
		}
	}
	return false
}

// pause 让输入法释放用户目录。在状态面板中切换的开关保存在它的内存里，这时才写入 user.yaml，
// 所以读写选项之前都要调用。输入法没有运行时不用处理。
func (e engine) pause() { e.send(weasel.StartMaintenance) }

// isReady 判断输入法是否已经启动。
func (e engine) isReady() bool {
	pipe, err := weasel.Open(pipeName)
	if err != nil {
		return false
	}
	pipe.Close()
	return true
}

// resume 恢复输入。部署程序结束时会自行恢复，只有不部署时才需要调用。
func (e engine) resume() { e.send(weasel.EndMaintenance) }

func (e engine) send(command uint32) {
	pipe, err := weasel.Open(pipeName)
	if errors.Is(err, os.ErrNotExist) {
		return
	}
	if err == nil {
		defer pipe.Close()
		_, err = pipe.Send(command, 0, 0, "")
	}
	if err != nil {
		slog.Warn("没有通知输入法", "错误", err)
	}
}

// deploy 重新部署并等待完成。
func (e engine) deploy() error {
	start := time.Now()
	command := e.deployer("/deploy")
	if err := command.Start(); err != nil {
		e.resume()
		return err
	}
	timer := time.AfterFunc(5*time.Minute, func() { command.Process.Kill() })
	err := command.Wait()
	if isExpired := !timer.Stop(); err != nil {
		e.resume()
		if isExpired {
			return errors.New("没有在规定时间内完成部署")
		}
		return fmt.Errorf("可能正在执行另一项部署：%w", err)
	}
	if path := e.problemLog(command.Process.Pid); path != "" {
		return fmt.Errorf("配置文件有错误，详细原因在 %s", path)
	}
	slog.Info("部署完成", "毫秒", time.Since(start).Milliseconds())
	return nil
}

// problemLog 返回记录了错误的日志文件。部署程序总是返回成功，出错时 librime 另写一个以进程编号命名的文件。
func (e engine) problemLog(process int) string {
	files, _ := filepath.Glob(filepath.Join(os.TempDir(), "rime-windows", fmt.Sprintf("*.%d.ERROR.log", process)))
	for _, file := range files {
		data, err := os.ReadFile(file)
		if err != nil {
			continue
		}
		for line := range strings.Lines(string(data)) {
			// 没有安装语法模型时也会报错，不影响输入。
			if strings.Contains(line, "[error]") && !strings.Contains(line, "gram") {
				return file
			}
		}
	}
	return ""
}

// warmUp 提前加载词库，否则部署后第一次打字会卡一下。所有程序共用中英文状态时不能预热，见 weasel.WarmUp。
func (e engine) warmUp() {
	if current, err := options.Load(e.paths); err != nil || current.Values()["remembers_mode"] != "true" {
		return
	}
	if err := weasel.WarmUp(pipeName, "RimeWindowsSettings.exe"); err != nil && !errors.Is(err, weasel.ErrInUse) {
		slog.Warn("没有预热输入法", "错误", err)
	}
}
