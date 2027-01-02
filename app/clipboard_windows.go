package main

import (
	"context"
	"errors"
	"log/slog"
	"runtime"
	"strings"
	"sync"
	"time"
	"unsafe"

	"github.com/Rhyme-IME/rhyme-webdav/mirror"
	"golang.org/x/sys/windows"
)

const (
	// clipboardInterval 是服务器不支持等待更新时的检查间隔。
	clipboardInterval = 5 * time.Second
	formatText        = 13
	messageUpdate     = 0x031D
	messageClose      = 0x0010
	// messageWrite 通知窗口线程写入 pending。
	messageWrite = 0x8000 + 1
)

var (
	user32   = windows.NewLazySystemDLL("user32.dll")
	kernel32 = windows.NewLazySystemDLL("kernel32.dll")

	createWindow     = user32.NewProc("CreateWindowExW")
	destroyWindow    = user32.NewProc("DestroyWindow")
	getMessage       = user32.NewProc("GetMessageW")
	postMessage      = user32.NewProc("PostMessageW")
	addListener      = user32.NewProc("AddClipboardFormatListener")
	sequenceNumber   = user32.NewProc("GetClipboardSequenceNumber")
	openClipboard    = user32.NewProc("OpenClipboard")
	closeClipboard   = user32.NewProc("CloseClipboard")
	emptyClipboard   = user32.NewProc("EmptyClipboard")
	getClipboard     = user32.NewProc("GetClipboardData")
	setClipboard     = user32.NewProc("SetClipboardData")
	hasFormat        = user32.NewProc("IsClipboardFormatAvailable")
	registerFormat   = user32.NewProc("RegisterClipboardFormatW")
	globalAlloc      = kernel32.NewProc("GlobalAlloc")
	globalFree       = kernel32.NewProc("GlobalFree")
	globalLock       = kernel32.NewProc("GlobalLock")
	globalUnlock     = kernel32.NewProc("GlobalUnlock")
	globalSize       = kernel32.NewProc("GlobalSize")
	copyMemory       = kernel32.NewProc("RtlMoveMemory")
	errClipboardBusy = errors.New("剪贴板被其他程序占用")
)

type message struct {
	window  uintptr
	id      uint32
	w, l    uintptr
	time    uint32
	x, y    int32
	private uint32
}

// clipboardWatcher 监听系统剪贴板。全部读写都在窗口所在的线程进行。
type clipboardWatcher struct {
	window uintptr
	copied chan mirror.Copied

	mutex   sync.Mutex
	pending string
}

// syncClipboard 持续同步剪贴板，直到 ctx 取消。report 收到无法同步的原因，正常时为空。
func (e engine) syncClipboard(ctx context.Context, config preferences, report func(string)) error {
	client, remote, err := config.connect()
	if err != nil {
		return err
	}
	watcher := &clipboardWatcher{copied: make(chan mirror.Copied, 1)}
	ready, finished := make(chan error, 1), make(chan struct{})
	go func() { defer close(finished); watcher.run(ready) }()
	if err := <-ready; err != nil {
		return err
	}
	defer func() {
		postMessage.Call(watcher.window, messageClose, 0, 0)
		<-finished
	}()
	slog.Info("剪贴板：开始同步")
	defer slog.Info("剪贴板：停止同步")
	clipboard := mirror.Clipboard{Client: client, Remote: remote, StatePath: e.file("clipboard-state.json"), Log: func(event string, err error) {
		if err != nil {
			slog.Warn("剪贴板："+event, "错误", err)
		} else {
			slog.Info("剪贴板：" + event)
		}
	}}
	clipboard.Run(ctx, clipboardInterval, watcher.copied, watcher.write, func(err error) {
		if err != nil {
			report(err.Error())
		} else {
			report("")
		}
	})
	return nil
}

func (c *clipboardWatcher) run(ready chan<- error) {
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	class, _ := windows.UTF16PtrFromString("STATIC")
	// HWND_MESSAGE，不显示也不参与窗口切换。
	window, _, err := createWindow.Call(0, uintptr(unsafe.Pointer(class)), 0, 0, 0, 0, 0, 0, ^uintptr(2), 0, 0, 0)
	if window == 0 {
		ready <- err
		return
	}
	defer destroyWindow.Call(window)
	c.window = window
	if ok, _, err := addListener.Call(window); ok == 0 {
		ready <- err
		return
	}
	// 启动时剪贴板里是什么都不需要说明。
	text, _ := c.read()
	c.send(mirror.Copied{Text: text, Initial: true})
	ready <- nil
	var own uintptr
	var item message
	for {
		// 监听的通知是投递的消息，不需要窗口过程。
		if result, _, _ := getMessage.Call(uintptr(unsafe.Pointer(&item)), window, 0, 0); int32(result) <= 0 {
			return
		}
		switch item.id {
		case messageClose:
			return
		case messageWrite:
			c.mutex.Lock()
			text := c.pending
			c.mutex.Unlock()
			if err := c.replace(text); err != nil {
				slog.Warn("剪贴板：已取回，但没有写入", "错误", err)
			}
			own, _, _ = sequenceNumber.Call()
		case messageUpdate:
			if current, _, _ := sequenceNumber.Call(); current == own {
				continue
			}
			text, reason := c.read()
			if reason != "" {
				slog.Info("剪贴板：没有上传", "原因", reason)
			}
			if text != "" {
				c.send(mirror.Copied{Text: text})
			}
		}
	}
}

// send 只保留最新的一条，不能让窗口线程等待网络。
func (c *clipboardWatcher) send(item mirror.Copied) {
	select {
	case <-c.copied:
	default:
	}
	c.copied <- item
}

func (c *clipboardWatcher) write(text string) {
	c.mutex.Lock()
	c.pending = text
	c.mutex.Unlock()
	postMessage.Call(c.window, messageWrite, 0, 0)
}

// open 打开剪贴板，其他程序可能正在使用，需要重试。
func (c *clipboardWatcher) open() error {
	for range 20 {
		if ok, _, _ := openClipboard.Call(c.window); ok != 0 {
			return nil
		}
		time.Sleep(25 * time.Millisecond)
	}
	return errClipboardBusy
}

// read 返回可以同步的文字，读不到时给出原因。
func (c *clipboardWatcher) read() (text, reason string) {
	if err := c.open(); err != nil {
		return "", err.Error()
	}
	defer closeClipboard.Call()
	if ok, _, _ := hasFormat.Call(formatText); ok == 0 {
		return "", "不是文字"
	}
	if isConfidential() {
		return "", "内容标记为保密"
	}
	data := clipboardData(formatText)
	units := make([]uint16, len(data)/2)
	for index := range units {
		units[index] = uint16(data[2*index]) | uint16(data[2*index+1])<<8
	}
	return windows.UTF16ToString(units), ""
}

// isConfidential 检查密码管理器用来要求不记录内容的格式。
func isConfidential() bool {
	format := func(name string) uintptr {
		pointer, _ := windows.UTF16PtrFromString(name)
		id, _, _ := registerFormat.Call(uintptr(unsafe.Pointer(pointer)))
		return id
	}
	if ok, _, _ := hasFormat.Call(format("ExcludeClipboardContentFromMonitorProcessing")); ok != 0 {
		return true
	}
	for _, name := range []string{"CanIncludeInClipboardHistory", "CanUploadToCloudClipboard"} {
		// 内容是一个 DWORD，为 0 时表示不允许。
		if data := clipboardData(format(name)); len(data) >= 4 && data[0]|data[1]|data[2]|data[3] == 0 {
			return true
		}
	}
	return false
}

func clipboardData(format uintptr) []byte {
	handle, _, _ := getClipboard.Call(format)
	if handle == 0 {
		return nil
	}
	size, _, _ := globalSize.Call(handle)
	address, _, _ := globalLock.Call(handle)
	if address == 0 || size == 0 {
		return nil
	}
	defer globalUnlock.Call(handle)
	data := make([]byte, size)
	copyMemory.Call(uintptr(unsafe.Pointer(&data[0])), address, size)
	return data
}

func (c *clipboardWatcher) replace(text string) error {
	units, err := windows.UTF16FromString(strings.ReplaceAll(text, "\n", "\r\n"))
	if err != nil {
		return err
	}
	size := uintptr(len(units) * 2)
	const movable = 2
	handle, _, err := globalAlloc.Call(movable, size)
	if handle == 0 {
		return err
	}
	address, _, err := globalLock.Call(handle)
	if address == 0 {
		globalFree.Call(handle)
		return err
	}
	copyMemory.Call(address, uintptr(unsafe.Pointer(&units[0])), size)
	globalUnlock.Call(handle)
	if err := c.open(); err != nil {
		globalFree.Call(handle)
		return err
	}
	defer closeClipboard.Call()
	emptyClipboard.Call()
	// 成功后内存归系统所有。
	if result, _, err := setClipboard.Call(formatText, handle); result == 0 {
		globalFree.Call(handle)
		return err
	}
	return nil
}
