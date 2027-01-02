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
	"time"

	"github.com/Rhyme-IME/rhyme-webdav/logs"
	"github.com/Rhyme-IME/rhyme-webdav/settings"
	"github.com/Rhyme-IME/rhyme-windows/app/options"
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
	// isPending 表示已写入、还没有部署。
	isPending bool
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
	// Accent 是系统强调色，依次用于浅色和深色。
	Accent []string `json:"accent"`
	Page   string   `json:"page"`
}

// Status 是正在进行的操作或结果，由 status 事件发送。
type Status struct {
	Step      string `json:"step"`
	Text      string `json:"text"`
	IsFailure bool   `json:"isFailure"`
}

func newApp(engine engine, page string) *App { return &App{engine: engine, page: page} }

func (a *App) start(ctx context.Context) {
	a.ctx = ctx
	slog.Info("打开设置", "版本", version)
	a.mutex.Lock()
	defer a.mutex.Unlock()
	a.engine.pause()
	a.engine.resume()
}

// stop 在退出前完成还没有开始的部署。
func (a *App) stop(context.Context) {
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
	current, err := options.Load(a.engine.paths)
	if err != nil {
		state.Problem = err.Error()
		return state
	}
	state.Values = current.Values()
	return state
}

// Change 修改选项并写入，稍后部署。
func (a *App) Change(changes settings.Values) (State, error) {
	a.mutex.Lock()
	defer a.mutex.Unlock()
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
	a.isPending = true
	a.deployPending()
}

func (a *App) deployPending() {
	if !a.isPending {
		return
	}
	a.isPending = false
	a.emit(Status{Step: "正在重新部署"})
	if err := a.engine.deploy(); err != nil {
		slog.Error("部署失败", "错误", err)
		a.emit(Status{Text: "部署失败，" + err.Error(), IsFailure: true})
		return
	}
	if current, err := options.Load(a.engine.paths); err == nil && current.Values()["remembers_mode"] == "true" {
		a.engine.warmUp()
	}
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
	return logs.Read(map[string]string{"settings": a.engine.logPath()}, 1000)
}

// ClearLogs 清空日志。
func (a *App) ClearLogs() error { return logs.Clear(a.engine.logPath()) }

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
