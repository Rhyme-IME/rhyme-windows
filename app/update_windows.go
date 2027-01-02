package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/Rhyme-IME/rhyme-webdav/mirror"
	"github.com/Rhyme-IME/rhyme-webdav/typing"
	"github.com/Rhyme-IME/rhyme-windows/app/options"
	"github.com/Rhyme-IME/rhyme-windows/app/update"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const serverName = "RimeWindowsServer.exe"

var (
	appSource      = update.Source{Repository: "Rhyme-IME/rhyme-windows", Release: "latest", Asset: "rhyme-windows.exe"}
	wanxiangSource = update.Source{Repository: "amzxyz/rime-wanxiang", Release: "latest", Asset: "rime-wanxiang-base.zip"}
	// 模型的标签固定为 LTS，用校验值区分版本。
	modelSource = update.Source{Repository: "amzxyz/RIME-LMDG", Release: "tags/LTS", Asset: modelName}
)

// updates 是上次检查的结果，后台检查后界面也能看到。
type updates struct {
	Time     time.Time       `json:"time"`
	App      *update.Package `json:"app"`
	Wanxiang *update.Package `json:"wanxiang"`
	Model    *update.Package `json:"model"`
}

// progress 报告正在进行的步骤，没有进度时为 0。
type progress func(step string, value float64)

// updateClient 在测试中用环境变量换成本机的服务。
func updateClient() update.Client { return update.Client{API: os.Getenv("RHYME_WINDOWS_UPDATE_API")} }

func (e engine) library() update.Library {
	return update.Library{Directory: e.file("wanxiang"), Bundled: filepath.Join(e.root, "data")}
}

func (e engine) model() string       { return filepath.Join(e.paths.User, modelName) }
func (e engine) modelDigest() string { return e.file("model.sha256") }

// availableUpdates 读取上次检查的结果，去掉已经安装的。
func (e engine) availableUpdates() updates {
	var result updates
	data, err := os.ReadFile(e.file("updates.json"))
	if err != nil || json.Unmarshal(data, &result) != nil {
		return updates{}
	}
	if result.App != nil && !update.IsNewer(result.App.Version, version) {
		result.App = nil
	}
	if result.Wanxiang != nil && !update.IsNewer(result.Wanxiang.Version, e.wanxiangVersion()) {
		result.Wanxiang = nil
	}
	if digest, _ := os.ReadFile(e.modelDigest()); result.Model != nil && e.hasModel() && string(digest) == result.Model.SHA256 {
		result.Model = nil
	}
	return result
}

// checkUpdates 检查三个组件并保存结果。
func (e engine) checkUpdates(ctx context.Context) (updates, error) {
	client := updateClient()
	result := updates{Time: time.Now()}
	for _, item := range []struct {
		source update.Source
		target **update.Package
	}{{wanxiangSource, &result.Wanxiang}, {modelSource, &result.Model}, {appSource, &result.App}} {
		found, err := client.Latest(ctx, item.source)
		if errors.Is(err, update.ErrNoRelease) && item.source == appSource {
			continue
		}
		if err != nil {
			slog.Error("检查更新失败", "错误", err)
			return updates{}, err
		}
		*item.target = &found
	}
	data, err := json.Marshal(result)
	if err != nil {
		return updates{}, err
	}
	if err := mirror.WriteFile(e.file("updates.json"), data, 0o600); err != nil {
		return updates{}, err
	}
	result = e.availableUpdates()
	slog.Info("已检查更新", "程序", packageVersion(result.App), "万象", packageVersion(result.Wanxiang))
	return result, nil
}

func packageVersion(item *update.Package) string {
	if item == nil {
		return "已是最新"
	}
	return item.Version
}

func (e engine) download(ctx context.Context, item update.Package, name, step string, report progress) (string, error) {
	path := e.file(filepath.Join("download", name))
	report(step, 0)
	err := updateClient().Download(ctx, item, path, func(value float64) { report(step, value) })
	return path, err
}

// updateWanxiang 下载、校验并试运行，通过后才切换。任何一步失败都继续使用原来的版本。
func (e engine) updateWanxiang(ctx context.Context, report progress) (string, error) {
	item := e.availableUpdates().Wanxiang
	if item == nil {
		return "", errors.New("没有新版本")
	}
	archive, err := e.download(ctx, *item, "wanxiang.zip", "正在下载万象 "+item.Version, report)
	if err != nil {
		return "", err
	}
	defer os.Remove(archive)
	report("正在试运行新版本", 0)
	library := e.library()
	staging, err := library.Unpack(archive)
	if err != nil {
		return "", err
	}
	defer os.RemoveAll(staging)
	if err := e.tryWanxiang(ctx, staging); err != nil {
		return "", err
	}
	target, err := library.Accept(staging)
	if err != nil {
		return "", err
	}
	if err := e.switchWanxiang(target, false, report); err != nil {
		return "", err
	}
	return "万象已更新到 " + update.Version(target), nil
}

// revertWanxiang 退回上一个版本，之后不再自动更新。
func (e engine) revertWanxiang(ctx context.Context, report progress) (string, error) {
	previous := e.library().Previous(e.paths.Shared)
	if previous == "" {
		return "", errors.New("没有可以退回的版本")
	}
	report("正在试运行上一个版本", 0)
	if err := e.tryWanxiang(ctx, previous); err != nil {
		return "", err
	}
	if err := e.switchWanxiang(previous, true, report); err != nil {
		return "", err
	}
	return "已退回到万象 " + update.Version(previous) + "，不再自动更新", nil
}

// switchWanxiang 切换万象的目录并重新部署，失败时换回原来的。
func (e engine) switchWanxiang(target string, isPinned bool, report progress) error {
	report("等待打字停顿", 0)
	if !typing.WaitForPause() {
		return errTyping
	}
	release, err := acquire(engineLock, engineWait)
	if err != nil {
		return err
	}
	defer release()
	report("正在切换版本", 0)
	old := e.paths.Shared
	err = e.restarted(func() error {
		if err := e.selectShared(target); err != nil {
			return err
		}
		return e.deploy()
	})
	if err != nil {
		return errors.Join(err, e.restarted(func() error { return errors.Join(e.selectShared(old), e.deploy()) }))
	}
	slog.Info("已切换到万象 " + update.Version(target))
	if err := e.library().Commit(target, old, isPinned); err != nil {
		slog.Warn("没有清理旧版本", "错误", err)
	}
	return nil
}

// selectShared 写入输入法读取的万象目录，使用随程序安装的版本时删除这一项。
func (e engine) selectShared(directory string) error {
	key, _, err := registry.CreateKey(registry.CURRENT_USER, `Software\rime-windows`, registry.SET_VALUE)
	if err != nil {
		return err
	}
	defer key.Close()
	if filepath.Clean(directory) != filepath.Clean(e.library().Bundled) {
		return key.SetStringValue("SharedDataDir", directory)
	}
	if err := key.DeleteValue("SharedDataDir"); !errors.Is(err, registry.ErrNotExist) {
		return err
	}
	return nil
}

// restarted 在输入法退出期间执行操作。它只在启动时读取万象的目录，语法模型在退出后才能替换。
func (e engine) restarted(work func() error) error {
	server := filepath.Join(e.root, serverName)
	e.pause()
	if err := exec.Command(server, "/quit").Run(); err != nil {
		return err
	}
	for range 50 {
		if !isRunning(serverName) {
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	err := work()
	command := exec.Command(server)
	command.Dir = e.root
	command.SysProcAttr = &syscall.SysProcAttr{CreationFlags: windows.DETACHED_PROCESS}
	if startErr := command.Start(); startErr != nil {
		return errors.Join(err, startErr)
	}
	command.Process.Release()
	for range 100 {
		if e.isReady() {
			e.warmUp()
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	return err
}

// prepareShared 在安装程序部署之前运行：程序自带的万象更新时改用自带的，否则更新其中的样式和插件。
func (e engine) prepareShared() error {
	library := e.library()
	preferred := library.Preferred(e.paths.Shared)
	if preferred != e.paths.Shared {
		slog.Info("改用程序自带的万象 " + update.Version(preferred))
		return e.selectShared(preferred)
	}
	if filepath.Dir(filepath.Clean(preferred)) != filepath.Clean(library.Directory) {
		return nil
	}
	_, err := library.Overlay(preferred)
	return err
}

// prepareOptions 在安装程序部署之前运行，关闭万象默认打开、而界面上默认关闭的选项。用户设置过的不修改。
func prepareOptions() error {
	// 万象的目录可能刚切换过，所以重新读取。
	current, err := findEngine()
	if err != nil {
		return err
	}
	loaded, err := options.Load(current.paths)
	if err != nil {
		return err
	}
	files, err := loaded.DisableClassifiers()
	if err != nil {
		return err
	}
	return options.Replace(current.paths.User, files)
}

// updateModel 下载并启用语法模型。
func (e engine) updateModel(ctx context.Context, report progress) (string, error) {
	item := e.availableUpdates().Model
	if item == nil {
		latest, err := updateClient().Latest(ctx, modelSource)
		if err != nil {
			return "", err
		}
		item = &latest
	}
	file, err := e.download(ctx, *item, modelName, "正在下载语法模型", report)
	if err != nil {
		return "", err
	}
	defer os.Remove(file)
	err = e.changeModel(report, func() error {
		if err := os.Rename(file, e.model()); err != nil {
			return err
		}
		return mirror.WriteFile(e.modelDigest(), []byte(item.SHA256), 0o600)
	})
	if err != nil {
		return "", err
	}
	slog.Info("已安装语法模型")
	return "语法模型已启用", nil
}

func (e engine) removeModel(_ context.Context, report progress) (string, error) {
	err := e.changeModel(report, func() error {
		for _, path := range []string{e.modelDigest(), e.model()} {
			if err := os.Remove(path); err != nil && !errors.Is(err, fs.ErrNotExist) {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return "", err
	}
	slog.Info("已删除语法模型")
	return "语法模型已删除", nil
}

func (e engine) changeModel(report progress, change func() error) error {
	report("等待打字停顿", 0)
	if !typing.WaitForPause() {
		return errTyping
	}
	release, err := acquire(engineLock, engineWait)
	if err != nil {
		return err
	}
	defer release()
	report("正在启用", 0)
	return e.restarted(func() error { return errors.Join(change(), e.deploy()) })
}

// updateApp 下载安装包并打开，安装程序会请求管理员权限，并关闭正在运行的设置程序。
func (e engine) updateApp(ctx context.Context, report progress) (string, error) {
	item := e.availableUpdates().App
	if item == nil {
		return "", errors.New("没有新版本")
	}
	if strings.ContainsAny(item.Version, `/\:`) {
		return "", errors.New("版本号无效")
	}
	file, err := e.download(ctx, *item, fmt.Sprintf("rhyme-windows-%s.exe", item.Version), "正在下载程序 "+item.Version, report)
	if err != nil {
		return "", err
	}
	slog.Info("打开安装程序", "版本", item.Version)
	if err := open(file); err != nil {
		return "", fmt.Errorf("没有打开安装程序：%w", err)
	}
	return "已打开安装程序", nil
}
