package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"os"
	"os/exec"
	"reflect"
	"syscall"
	"time"

	"github.com/Rhyme-IME/rhyme-webdav/mirror"
	"golang.org/x/sys/windows"
)

// 没有界面的运行方式。
const (
	// backgroundCommand 常驻后台，负责自动同步、剪贴板和检查更新，登录时启动。
	backgroundCommand = "--background"
	// prepareCommand 由安装程序在部署之前运行。
	prepareCommand = "--prepare"
	// runCommand 执行一项操作并输出结果，供测试使用。
	runCommand = "--run"
)

const (
	pollInterval  = 2 * time.Second
	syncInterval  = time.Hour
	checkInterval = 24 * time.Hour
	// startDelay 避开登录时的繁忙。
	startDelay = time.Minute
)

func (e engine) startBackground() {
	release, err := acquire(backgroundLock, 0)
	if err != nil {
		return
	}
	release()
	program, err := os.Executable()
	if err == nil {
		command := exec.Command(program, backgroundCommand)
		command.Dir = e.root
		command.SysProcAttr = &syscall.SysProcAttr{CreationFlags: windows.DETACHED_PROCESS}
		if err = command.Start(); err == nil {
			err = command.Process.Release()
		}
	}
	if err != nil {
		slog.Error("没有启动后台同步", "错误", err)
	}
}

func (e engine) clipboardProblem() string {
	data, _ := os.ReadFile(e.file("clipboard-problem.txt"))
	return string(data)
}

func (e engine) setClipboardProblem(text string) {
	if text == e.clipboardProblem() {
		return
	}
	if err := mirror.WriteFile(e.file("clipboard-problem.txt"), []byte(text), 0o600); err != nil {
		slog.Warn("没有保存剪贴板状态", "错误", err)
	}
}

// runBackground 一直运行到进程结束。
func (e engine) runBackground() error {
	release, err := acquire(backgroundLock, 0)
	if errors.Is(err, errBusy) {
		return nil
	}
	if err != nil {
		return err
	}
	defer release()
	slog.Info("后台同步已启动", "版本", version)
	// 安装程序更新后留下的安装包。
	e.inBackground(func(current engine) { os.RemoveAll(current.file("download")) })
	began := time.Now()
	var clipboardConfig preferences
	stopClipboard := func() {}
	var checked time.Time
	for ; ; time.Sleep(pollInterval) {
		config, err := e.loadPreferences()
		if err != nil {
			continue
		}
		wanted := config
		wanted.AutoSync, wanted.AutoUpdate, wanted.SyncsSettings = false, false, false
		wanted.ExcludedSettings = nil
		if !reflect.DeepEqual(wanted, clipboardConfig) {
			clipboardConfig = wanted
			stopClipboard()
			stopClipboard = e.startClipboard(wanted)
		}
		if time.Since(began) < startDelay {
			continue
		}
		if last := e.lastSync(); config.AutoSync && config.isConfigured() && (last == nil || isDue(last.Time, syncInterval)) {
			e.inBackground(func(current engine) { current.synchronize(context.Background(), func(string) {}) })
		}
		// 检查失败时也要隔一段时间再试。
		if isDue(e.availableUpdates().Time, checkInterval) && isDue(checked, syncInterval) {
			checked = time.Now()
			e.inBackground(func(current engine) { current.checkInBackground(config) })
		}
	}
}

// isDue 按时刻判断，睡眠后也准确。时钟被调回过去时立即执行。
func isDue(last time.Time, interval time.Duration) bool {
	elapsed := time.Since(last.Round(0))
	return elapsed >= interval || elapsed < 0
}

// inBackground 在没有其他操作时执行。万象的目录可能已经切换，所以重新读取。
func (e engine) inBackground(work func(engine)) {
	release, err := acquire(taskLock, 0)
	if err != nil {
		return
	}
	defer release()
	if current, err := findEngine(); err == nil {
		work(current)
	}
}

func (e engine) checkInBackground(config preferences) {
	found, err := e.checkUpdates(context.Background())
	if err != nil || found.Wanxiang == nil || !config.AutoUpdate || e.library().IsPinned() {
		return
	}
	if _, err := e.updateWanxiang(context.Background(), func(string, float64) {}); err != nil {
		slog.Error("自动更新万象失败", "错误", err)
	}
}

// startClipboard 返回停止的函数。关闭同步时删除状态，重新打开后不上传其间复制的内容。
func (e engine) startClipboard(config preferences) func() {
	e.setClipboardProblem("")
	if !config.SyncsClipboard || !config.isConfigured() {
		os.Remove(e.file("clipboard-state.json"))
		return func() {}
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		for ctx.Err() == nil {
			if err := e.syncClipboard(ctx, config, e.setClipboardProblem); err != nil {
				slog.Error("剪贴板同步没有启动", "错误", err)
				e.setClipboardProblem(err.Error())
			}
			select {
			case <-ctx.Done():
			case <-time.After(30 * time.Second):
			}
		}
	}()
	return func() { cancel(); <-done }
}

// task 是一项可以由界面或 --run 执行的操作，返回完成后的说明。
type task func(e engine, ctx context.Context, report progress) (string, error)

var tasks = map[string]task{
	"sync": func(e engine, ctx context.Context, report progress) (string, error) {
		result, err := e.synchronize(ctx, func(step string) { report(step, 0) })
		return result.Text, err
	},
	"import": func(e engine, ctx context.Context, report progress) (string, error) {
		return e.importWeasel(ctx, func(step string) { report(step, 0) })
	},
	"check": func(e engine, ctx context.Context, report progress) (string, error) {
		report("正在检查更新", 0)
		found, err := e.checkUpdates(ctx)
		if err == nil && found.App == nil && found.Wanxiang == nil && (found.Model == nil || !e.hasModel()) {
			return "已是最新版本", nil
		}
		if err != nil {
			return "", err
		}
		return "有新版本", nil
	},
	"wanxiang":     engine.updateWanxiang,
	"revert":       engine.revertWanxiang,
	"model":        engine.updateModel,
	"remove-model": engine.removeModel,
	"app":          engine.updateApp,
}

func (e engine) runTask(ctx context.Context, name string, report progress) (string, error) {
	work, ok := tasks[name]
	if !ok {
		return "", fmt.Errorf("没有操作 %s", name)
	}
	release, err := acquire(taskLock, 0)
	if err != nil {
		return "", err
	}
	defer release()
	return work(e, ctx, report)
}

// runHeadless 执行一项操作，在标准输出中逐行写 JSON。connect 从标准输入读取 connection。
func (e engine) runHeadless(name string, input io.Reader, output io.Writer) int {
	encoder := json.NewEncoder(output)
	last := ""
	var text string
	var err error
	if name == "connect" {
		var form connection
		if err = json.NewDecoder(input).Decode(&form); err == nil {
			err = e.saveConnection(form)
		}
	} else {
		text, err = e.runTask(context.Background(), name, func(step string, _ float64) {
			if step != last {
				last = step
				encoder.Encode(map[string]string{"step": step})
			}
		})
	}
	if err != nil {
		encoder.Encode(map[string]string{"error": err.Error()})
		return 1
	}
	encoder.Encode(map[string]string{"text": text})
	return 0
}
