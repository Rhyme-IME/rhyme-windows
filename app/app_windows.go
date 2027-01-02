package main

import (
	"context"
	"encoding/hex"
	"errors"
	"fmt"
	"log/slog"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/Rhyme-IME/rhyme-webdav/logs"
	"github.com/Rhyme-IME/rhyme-webdav/rime"
	"github.com/Rhyme-IME/rhyme-webdav/settings"
	"github.com/Rhyme-IME/rhyme-windows/app/options"
	"github.com/Rhyme-IME/rhyme-windows/app/update"
	"github.com/wailsapp/wails/v2/pkg/runtime"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

// version 在编译时写入，见 scripts/build.ps1。
var version = "0.0.0"

// deployDelay 是最后一次修改到部署的间隔，连续修改时只部署一次。
const deployDelay = 800 * time.Millisecond

// App 的公开方法由界面调用，与 frontend/src/lib/api.ts 一致。
type App struct {
	ctx    context.Context
	engine engine
	page   string

	// mutex 保证读写选项和部署不同时进行。
	mutex sync.Mutex
	timer *time.Timer
	// preferencesMutex 保证连续修改同步和更新的设置时，后一次不覆盖前一次。
	preferencesMutex sync.Mutex
	// needsSettingsSync 表示重新打开了某个同步项，需要取得其他设备的修改。
	needsSettingsSync atomic.Bool
	// isPending 表示已写入、还没有部署。其间一直持有 release 对应的锁，后台不会同时合并或部署。
	isPending bool
	release   func()

	// stopTask 取消正在进行的同步或更新，tasks 等待它结束。
	taskContext context.Context
	stopTask    context.CancelFunc
	tasks       sync.WaitGroup
}

// State 是界面显示的全部内容。
type State struct {
	// Values 不包含由手写的配置文件决定、界面无法修改的选项。
	Values   settings.Values  `json:"values"`
	Problem  string           `json:"problem"`
	Version  string           `json:"version"`
	Wanxiang string           `json:"wanxiang"`
	HasModel bool             `json:"hasModel"`
	Plugins  []options.Plugin `json:"plugins"`
	Sync     SyncState        `json:"sync"`
	// Synced 是与其他设备一致的选项。
	Synced     []string `json:"synced"`
	AutoUpdate bool     `json:"autoUpdate"`
	Updates    updates  `json:"updates"`
	// Previous 是可以退回的万象版本，没有时为空。
	Previous string `json:"previous"`
	// Accent 是系统强调色，依次用于浅色和深色。
	Accent []string `json:"accent"`
	Page   string   `json:"page"`
}

// SyncState 是同步页面显示的内容，不包含密码。
type SyncState struct {
	Server           string   `json:"server"`
	Username         string   `json:"username"`
	Directory        string   `json:"directory"`
	AutoSync         bool     `json:"autoSync"`
	SyncsSettings    bool     `json:"syncsSettings"`
	SyncsClipboard   bool     `json:"syncsClipboard"`
	ExcludedSettings []string `json:"excludedSettings"`
	ClipboardProblem string   `json:"clipboardProblem"`
	Name             string   `json:"name"`
	Device           string   `json:"device"`
	Last             *outcome `json:"last"`
}

// Status 是正在进行的操作或结果，由 status 事件发送。
type Status struct {
	Step string `json:"step"`
	// Progress 在 0 到 1 之间，无法得知时为 0。
	Progress  float64 `json:"progress"`
	Text      string  `json:"text"`
	IsFailure bool    `json:"isFailure"`
}

func newApp(engine engine, page string) *App {
	ctx, cancel := context.WithCancel(context.Background())
	return &App{engine: engine, page: page, taskContext: ctx, stopTask: cancel}
}

func (a *App) start(ctx context.Context) {
	a.ctx = ctx
	slog.Info("打开设置", "版本", version)
	a.mutex.Lock()
	defer a.mutex.Unlock()
	// 后台正在合并或部署时，开关已经写入文件。
	if release, err := acquire(engineLock, 0); err == nil {
		defer release()
		a.engine.pause()
		a.engine.resume()
	}
}

// stop 在退出前完成还没有开始的部署，并等正在切换的版本切换完。
func (a *App) stop(context.Context) {
	a.stopTask()
	a.tasks.Wait()
	a.mutex.Lock()
	defer a.mutex.Unlock()
	if a.timer != nil {
		a.timer.Stop()
	}
	a.deployPending()
}

// Load 读取现在的选项。
func (a *App) Load() State {
	a.mutex.Lock()
	defer a.mutex.Unlock()
	return a.state()
}

func (a *App) state() State {
	state := State{
		Values: settings.Values{}, Version: version, Wanxiang: a.engine.wanxiangVersion(),
		HasModel: a.engine.hasModel(), Plugins: options.LoadPlugins(a.engine.paths.Shared), Accent: accentColors(), Page: a.page,
	}
	config, err := a.engine.loadPreferences()
	if err != nil {
		state.Problem = err.Error()
	}
	state.Sync = SyncState{
		Server: config.Server, Username: config.Username, Directory: config.Directory,
		AutoSync: config.AutoSync, SyncsSettings: config.SyncsSettings, SyncsClipboard: config.SyncsClipboard, ExcludedSettings: append([]string{}, config.ExcludedSettings...),
		ClipboardProblem: a.engine.clipboardProblem(), Name: a.engine.deviceName(), Last: a.engine.lastSync(),
	}
	if installation, err := rime.ReadInstallation(a.engine.paths.User); err == nil {
		state.Sync.Device = installation.ID
	}
	state.AutoUpdate, state.Updates = config.AutoUpdate, a.engine.availableUpdates()
	if previous := a.engine.library().Previous(a.engine.paths.Shared); previous != "" {
		state.Previous = update.Version(previous)
	}
	state.Synced = []string{}
	current, err := options.Load(a.engine.paths)
	if err != nil {
		state.Problem = err.Error()
		return state
	}
	state.Values = current.Values()
	state.Synced = a.engine.syncedOptions(config, state.Values)
	return state
}

// Change 修改选项并写入，稍后部署。
func (a *App) Change(changes settings.Values) (State, error) {
	a.mutex.Lock()
	defer a.mutex.Unlock()
	if err := a.hold(); err != nil {
		return a.state(), err
	}
	a.engine.pause()
	err := func() error {
		current, err := options.Load(a.engine.paths)
		if err != nil {
			return err
		}
		files, err := current.Apply(changes)
		if err != nil {
			return err
		}
		return options.Replace(a.engine.paths.User, files)
	}()
	if err != nil {
		if !a.isPending {
			a.engine.resume()
			a.unhold()
		}
		slog.Error("没有保存选项", "错误", err)
		return a.state(), err
	}
	slog.Info("已修改选项", "项目", slices.Sorted(maps.Keys(changes)))
	a.isPending = true
	if a.timer != nil {
		a.timer.Stop()
	}
	a.timer = time.AfterFunc(deployDelay, func() {
		a.mutex.Lock()
		defer a.mutex.Unlock()
		a.deployPending()
	})
	return a.state(), nil
}

// Deploy 立即重新部署。
func (a *App) Deploy() {
	a.mutex.Lock()
	defer a.mutex.Unlock()
	if err := a.hold(); err != nil {
		a.emit(Status{Text: err.Error(), IsFailure: true})
		return
	}
	a.isPending = true
	a.deployPending()
}

// hold 取得修改配置和部署的锁，已经持有时不重复取得。
func (a *App) hold() error {
	if a.release != nil {
		return nil
	}
	release, err := acquire(engineLock, 15*time.Second)
	a.release = release
	return err
}

func (a *App) unhold() {
	if a.release != nil {
		a.release()
		a.release = nil
	}
}

// Connect 测试连接后保存服务器和账号。密码留空时沿用已保存的。
func (a *App) Connect(form connection) (State, error) {
	return a.withEngine(func(e engine) error { return e.saveConnection(form) })
}

// Disconnect 移除服务器账号，词库和服务器上的文件都保留。
func (a *App) Disconnect() (State, error) { return a.withEngine(engine.disconnect) }

// Rename 修改本机在其他设备上显示的名称。
func (a *App) Rename(name string) (State, error) {
	return a.withEngine(func(e engine) error { return e.rename(name) })
}

// SetPreference 修改同步和更新的开关，由后台程序读取。
func (a *App) SetPreference(name string, isOn bool) (State, error) {
	return a.withEngine(func(e engine) error {
		a.preferencesMutex.Lock()
		defer a.preferencesMutex.Unlock()
		config, err := e.loadPreferences()
		if err != nil {
			return err
		}
		switch name {
		case "autoSync":
			config.AutoSync = isOn
		case "syncsSettings":
			config.SyncsSettings = isOn
		case "syncsClipboard":
			if isOn && isRunning("RimeSync.exe") {
				return errors.New("RimeSync 正在运行，两者不能同时同步剪贴板，需要先退出 RimeSync")
			}
			config.SyncsClipboard = isOn
		case "autoUpdate":
			config.AutoUpdate = isOn
		default:
			return fmt.Errorf("没有选项 %s", name)
		}
		slog.Info("已修改同步或更新选项", "项目", name, "打开", isOn)
		return e.savePreferences(config)
	})
}

// SetSyncItems 选择本机是否同步几项万象设置，10 组模糊音一起修改。离开页面时由 SyncChanged 同步。
func (a *App) SetSyncItems(keys []string, isOn bool) (State, error) {
	return a.withEngine(func(e engine) error {
		for _, key := range keys {
			if !slices.Contains(settings.Keys(), key) {
				return fmt.Errorf("没有同步项 %s", key)
			}
		}
		a.preferencesMutex.Lock()
		defer a.preferencesMutex.Unlock()
		config, err := e.loadPreferences()
		if err != nil {
			return err
		}
		config.ExcludedSettings = slices.DeleteFunc(config.ExcludedSettings, func(name string) bool { return slices.Contains(keys, name) })
		if !isOn {
			config.ExcludedSettings = append(config.ExcludedSettings, keys...)
			slices.Sort(config.ExcludedSettings)
		}
		if err := e.savePreferences(config); err != nil {
			return err
		}
		if isOn {
			a.needsSettingsSync.Store(true)
		}
		return nil
	})
}

// withEngine 执行需要联网或修改设置的操作，期间不阻塞界面读取状态。
func (a *App) withEngine(work func(engine) error) (State, error) {
	a.mutex.Lock()
	current := a.engine
	a.mutex.Unlock()
	err := work(current)
	if err != nil {
		slog.Error("操作失败", "错误", err)
	}
	return a.Load(), err
}

// Run 执行 tasks 中的一项操作，用 status 事件报告进度，完成后返回新的状态。
func (a *App) Run(name string) (State, error) {
	a.tasks.Add(1)
	defer a.tasks.Done()
	a.mutex.Lock()
	// 刚修改的选项先部署，否则要等它释放锁。
	a.deployPending()
	current := a.engine
	a.mutex.Unlock()
	text, err := current.runTask(a.taskContext, name, func(step string, value float64) { a.emit(Status{Step: step, Progress: value}) })
	a.reloadEngine()
	if err != nil {
		if !errors.Is(err, errBusy) {
			slog.Error("操作失败", "错误", err)
		}
		a.emit(Status{})
		return a.Load(), err
	}
	a.emit(Status{Text: text})
	return a.Load(), nil
}

// SyncChanged 在离开选项页面时同步万象设置，没有改动时不联网。正在进行其他操作时留给下一次自动同步。
func (a *App) SyncChanged() (State, error) {
	a.tasks.Add(1)
	defer a.tasks.Done()
	a.mutex.Lock()
	a.deployPending()
	current := a.engine
	a.mutex.Unlock()
	release, err := acquire(taskLock, 0)
	if err != nil {
		return a.Load(), nil
	}
	defer release()
	hasStarted := false
	force := a.needsSettingsSync.Swap(false)
	err = current.syncChangedSettings(a.taskContext, force, func(step string) {
		hasStarted = true
		a.emit(Status{Step: step})
	})
	if hasStarted {
		a.emit(Status{})
	}
	if err != nil && force {
		a.needsSettingsSync.Store(true)
	}
	if errors.Is(err, errTyping) {
		err = nil
	}
	return a.Load(), err
}

// reloadEngine 在切换万象的版本后重新读取目录。
func (a *App) reloadEngine() {
	current, err := findEngine()
	if err != nil {
		slog.Error("无法读取安装信息", "错误", err)
		return
	}
	a.mutex.Lock()
	defer a.mutex.Unlock()
	a.engine = current
}

func (a *App) deployPending() {
	if !a.isPending {
		return
	}
	a.isPending = false
	defer a.unhold()
	a.emit(Status{Step: "正在重新部署"})
	if err := a.engine.deploy(); err != nil {
		slog.Error("部署失败", "错误", err)
		a.emit(Status{Text: "部署失败，" + err.Error(), IsFailure: true})
		return
	}
	a.engine.warmUp()
	a.emit(Status{Text: "已生效"})
}

func (a *App) emit(status Status) { runtime.EventsEmit(a.ctx, "status", status) }

// OpenUserDirectory 在资源管理器中打开用户目录。
func (a *App) OpenUserDirectory() error { return open(a.engine.paths.User) }

// OpenNotices 打开第三方许可。
func (a *App) OpenNotices() error {
	return open(filepath.Join(a.engine.root, "THIRD_PARTY_NOTICES.txt"))
}

// Logs 返回日志，从新到旧。
func (a *App) Logs() ([]logs.Entry, error) {
	return logs.Read(map[string]string{"settings": a.engine.logPath(), "background": a.engine.backgroundLogPath()}, 1000)
}

// ClearLogs 清空日志。
func (a *App) ClearLogs() error { return logs.Clear(a.engine.logPath(), a.engine.backgroundLogPath()) }

// ExportLogs 把界面上显示的日志另存为文件。
func (a *App) ExportLogs(onlyProblems bool) error {
	entries, err := a.Logs()
	if err != nil {
		return err
	}
	path, err := runtime.SaveFileDialog(a.ctx, runtime.SaveDialogOptions{
		Title: "导出日志", DefaultFilename: "rhyme-windows-log.txt",
		Filters: []runtime.FileFilter{{DisplayName: "文本文件", Pattern: "*.txt"}},
	})
	if err != nil || path == "" {
		return err
	}
	var text strings.Builder
	for _, entry := range entries {
		if entry.Problem || !onlyProblems {
			fmt.Fprintf(&text, "%s  %s\r\n", entry.Time.Local().Format("01-02 15:04:05"), entry.Text)
		}
	}
	return os.WriteFile(path, []byte(text.String()), 0o644)
}

// accentColors 读取系统强调色。浅色时用深一级的，深色时用浅两级的，与 Windows 自带的程序相同。
func accentColors() []string {
	fallback := []string{"#0067c0", "#4cc2ff"}
	key, err := registry.OpenKey(registry.CURRENT_USER, `Software\Microsoft\Windows\CurrentVersion\Explorer\Accent`, registry.QUERY_VALUE)
	if err != nil {
		return fallback
	}
	defer key.Close()
	palette, _, err := key.GetBinaryValue("AccentPalette")
	if err != nil || len(palette) < 20 {
		return fallback
	}
	return []string{"#" + hex.EncodeToString(palette[16:19]), "#" + hex.EncodeToString(palette[4:7])}
}

func open(path string) error {
	target, err := windows.UTF16PtrFromString(path)
	if err != nil {
		return err
	}
	return windows.ShellExecute(0, nil, target, nil, nil, windows.SW_SHOWNORMAL)
}

func showError(err error) {
	text, textErr := windows.UTF16PtrFromString(err.Error())
	caption, captionErr := windows.UTF16PtrFromString(title)
	if errors.Join(textErr, captionErr) == nil {
		windows.MessageBox(0, text, caption, windows.MB_OK|windows.MB_ICONERROR)
	}
}
