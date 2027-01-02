// 设置程序。由输入法的菜单打开，关闭窗口后退出；带 --background 时没有界面，常驻后台负责同步和检查更新。
package main

import (
	"embed"
	"errors"
	"io"
	"io/fs"
	"log"
	"log/slog"
	"os"
	"path/filepath"
	"strings"

	"github.com/wailsapp/wails/v2"
	wailslogger "github.com/wailsapp/wails/v2/pkg/logger"
	"github.com/wailsapp/wails/v2/pkg/options"
	"github.com/wailsapp/wails/v2/pkg/options/assetserver"
	"github.com/wailsapp/wails/v2/pkg/options/windows"
	"github.com/wailsapp/wails/v2/pkg/runtime"
	"golang.org/x/sys/windows/registry"
)

//go:embed all:frontend/dist
var assets embed.FS

const title = "韵设置"

func main() {
	if len(os.Args) > 1 && os.Args[1] == trialCommand {
		os.Exit(runTrial(os.Args[2:], os.Stdout))
	}
	if err := run(); err != nil {
		// 没有界面时不能弹出窗口，否则会卡住安装程序。
		if len(os.Args) < 2 || !strings.HasPrefix(os.Args[1], "--") {
			showError(err)
		}
		os.Exit(1)
	}
}

func run() error {
	engine, err := findEngine()
	if err != nil {
		return err
	}
	path := engine.logPath()
	if len(os.Args) == 2 && os.Args[1] == backgroundCommand {
		path = engine.backgroundLogPath()
	}
	file, err := openLog(path)
	if err != nil {
		return err
	}
	defer file.Close()
	slog.SetDefault(slog.New(slog.NewTextHandler(file, nil)))
	// 界面框架用标准库的 log 输出内部信息，不写进给用户看的日志。
	log.SetOutput(io.Discard)

	switch {
	case len(os.Args) == 2 && os.Args[1] == backgroundCommand:
		return engine.runBackground()
	case len(os.Args) == 2 && os.Args[1] == prepareCommand:
		return errors.Join(engine.prepareShared(), prepareOptions())
	case len(os.Args) == 3 && os.Args[1] == runCommand:
		os.Exit(engine.runHeadless(os.Args[2], os.Stdin, os.Stdout))
	}

	dist, err := fs.Sub(assets, "frontend/dist")
	if err != nil {
		return err
	}
	engine.startBackground()
	app := newApp(engine, pageArgument(os.Args[1:]))
	return wails.Run(&options.App{
		Title: title,
		Width: 760, Height: 560, MinWidth: 680, MinHeight: 440,
		// 标题栏由界面绘制，见 frontend/src/components/titlebar.tsx。窗口的阴影和圆角仍由系统绘制。
		Frameless:          true,
		AssetServer:        &assetserver.Options{Assets: dist},
		BackgroundColour:   options.NewRGBA(0, 0, 0, 0),
		OnStartup:          app.start,
		OnShutdown:         app.stop,
		Bind:               []any{app},
		LogLevelProduction: wailslogger.ERROR,
		SingleInstanceLock: &options.SingleInstanceLock{
			UniqueId: "rime-windows-settings",
			OnSecondInstanceLaunch: func(data options.SecondInstanceData) {
				runtime.WindowUnminimise(app.ctx)
				runtime.WindowShow(app.ctx)
				if page := pageArgument(data.Args); page != "" {
					runtime.EventsEmit(app.ctx, "page", page)
				}
			},
		},
		Windows: &windows.Options{
			WebviewIsTransparent: true,
			WindowIsTranslucent:  true,
			BackdropType:         windows.Mica,
			DisablePinchZoom:     true,
			WebviewUserDataPath:  filepath.Join(engine.home, "webview"),
			Messages: &windows.Messages{
				InstallationRequired: "设置界面需要 WebView2 运行时。按“确定”下载并安装。",
				UpdateRequired:       "WebView2 运行时需要更新。按“确定”下载并安装。",
				MissingRequirements:  "缺少 WebView2",
				Webview2NotInstalled: "没有安装 WebView2 运行时",
				Error:                "错误",
				FailedToInstall:      "WebView2 运行时安装失败",
				DownloadPage:         "设置界面需要 WebView2 运行时。按“确定”打开下载页面。",
				PressOKToInstall:     "按“确定”安装。",
				ContactAdmin:         "设置界面需要 WebView2 运行时，需要由管理员安装。",
				InvalidFixedWebview2: "WebView2 运行时无效",
				WebView2ProcessCrash: "WebView2 已停止运行，需要重新打开设置。",
			},
		},
	})
}

// pageArgument 返回命令行指定的页面，名称与 frontend/src/App.tsx 一致。
func pageArgument(arguments []string) string {
	if len(arguments) == 1 {
		return arguments[0]
	}
	return ""
}

// openLog 打开日志，过大时换新文件，旧的保留一份。
func openLog(path string) (*os.File, error) {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return nil, err
	}
	if info, err := os.Stat(path); err == nil && info.Size() > 1<<20 {
		if err := os.Rename(path, path+".old"); err != nil {
			return nil, err
		}
	}
	return os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
}

func readRegistry(root registry.Key, name string, view uint32) string {
	return readValue(root, `Software\rime-windows`, name, view)
}

func readValue(root registry.Key, path, name string, view uint32) string {
	key, err := registry.OpenKey(root, path, registry.QUERY_VALUE|view)
	if err != nil {
		return ""
	}
	defer key.Close()
	value, _, err := key.GetStringValue(name)
	if err != nil {
		return ""
	}
	return value
}
