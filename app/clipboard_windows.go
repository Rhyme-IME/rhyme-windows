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
	messageTimer      = 0x0113
	// messageWrite 通知窗口线程写入 pending。
	messageWrite = 0x8000 + 1

	// settleDelay 是剪贴板停止变化后到读取的时间。很多程序分两三次写完一次复制，
	// 其间打开剪贴板会使它复制失败，用户也常在复制后马上粘贴。
	settleDelay = 400 * time.Millisecond
	// settleLimit 是一直在变化时最多推迟的时间。
	settleLimit = 2 * time.Second
	// busyDelay 是剪贴板被占用时再次尝试的间隔，期间不阻塞窗口线程。
	busyDelay    = 100 * time.Millisecond
	busyAttempts = 30
	// echoPeriod 内本机复制过的内容又从服务器传回来时，不写入剪贴板。
	// RustDesk 等程序也会同步剪贴板，另一台设备会把它再上传一次，可能晚于本机的下一次复制。
	echoPeriod = 10 * time.Second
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
	openWindow       = user32.NewProc("GetOpenClipboardWindow")
	setTimer         = user32.NewProc("SetTimer")
	killTimer        = user32.NewProc("KillTimer")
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
	// recent 是最近在本机复制的内容和时间，只保存在内存中。
	recent map[string]time.Time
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
	seen, _, _ := sequenceNumber.Call()
	text, _ := c.read()
	c.send(mirror.Copied{Text: text, Initial: true})
	ready <- nil
	var timer uintptr
	wake := func(delay time.Duration) {
		timer, _, _ = setTimer.Call(window, 1, uintptr(delay.Milliseconds()), 0)
	}
	// changed 是这一轮变化开始的时间，为零时没有等待读取的内容。
	var changed time.Time
	writing := false
	attempts := 0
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
			if !changed.IsZero() {
				// 本机的新内容还没有读取，以它为准。
				continue
			}
			writing, attempts = true, 0
			wake(0)
		case messageUpdate:
			if current, _, _ := sequenceNumber.Call(); current == seen {
				continue
			}
			// 用户刚复制了新内容，不再写入其他设备的。
			writing, attempts = false, 0
			if changed.IsZero() {
				changed = time.Now()
			}
			wake(min(settleDelay, max(0, settleLimit-time.Since(changed))))
		case messageTimer:
			killTimer.Call(window, timer)
			if !writing && changed.IsZero() {
				continue
			}
			attempts++
			current, _, _ := sequenceNumber.Call()
			if writing && current != seen {
				// 变化的通知还没有处理，以本机的新内容为准。
				writing = false
				continue
			}
			var err error
			if writing {
				c.mutex.Lock()
				text := c.pending
				c.mutex.Unlock()
				if err = c.replace(text); err == nil {
					seen, _, _ = sequenceNumber.Call()
				}
			} else {
				var text, reason string
				if text, reason, err = c.tryRead(); err == nil {
					seen = current
					changed = time.Time{}
					if reason != "" {
						slog.Info("剪贴板：没有上传", "原因", reason)
					}
					if text != "" {
						c.remember(text)
						c.send(mirror.Copied{Text: text})
					}
				}
			}
			switch {
			case err == nil:
				writing = false
			case errors.Is(err, errClipboardBusy) && attempts < busyAttempts:
				wake(busyDelay)
			case writing:
				slog.Warn("剪贴板：已取回，但没有写入", "错误", err)
				writing = false
			default:
				slog.Info("剪贴板：没有上传", "原因", err)
				seen = current
				changed = time.Time{}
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

// remember 记下本机复制的内容，并清除过期的。换行与服务器上的一致。
func (c *clipboardWatcher) remember(text string) {
	c.mutex.Lock()
	defer c.mutex.Unlock()
	if c.recent == nil {
		c.recent = map[string]time.Time{}
	}
	for old, copied := range c.recent {
		if time.Since(copied) > echoPeriod {
			delete(c.recent, old)
		}
	}
	c.recent[strings.ReplaceAll(text, "\r\n", "\n")] = time.Now()
}

func (c *clipboardWatcher) write(text string) {
	c.mutex.Lock()
	copied, known := c.recent[text]
	isEcho := known && time.Since(copied) <= echoPeriod
	if !isEcho {
		c.pending = text
	}
	c.mutex.Unlock()
	if isEcho {
		slog.Info("剪贴板：取回的是本机刚复制过的内容，没有写入")
		return
	}
	postMessage.Call(c.window, messageWrite, 0, 0)
}

// open 打开剪贴板，被其他程序占用时返回 errClipboardBusy，由调用方稍后再试。
func (c *clipboardWatcher) open() error {
	if window, _, _ := openWindow.Call(); window == 0 {
		if ok, _, _ := openClipboard.Call(c.window); ok != 0 {
			return nil
		}
	}
	return errClipboardBusy
}

// read 返回可以同步的文字，读不到时给出原因。
func (c *clipboardWatcher) read() (text, reason string) {
	text, reason, err := c.tryRead()
	if err != nil {
		reason = err.Error()
	}
	return text, reason
}

// tryRead 只在取数据时打开剪贴板，能不打开就判断的先判断。
func (c *clipboardWatcher) tryRead() (text, reason string, err error) {
	if ok, _, _ := hasFormat.Call(formatText); ok == 0 {
		return "", "不是文字", nil
	}
	if ok, _, _ := hasFormat.Call(formatExclude); ok != 0 {
		return "", "内容标记为保密", nil
	}
	if err := c.open(); err != nil {
		return "", "", err
	}
	confidential := isConfidential()
	var data []byte
	if !confidential {
		data = clipboardData(formatText)
	}
	closeClipboard.Call()
	if confidential {
		return "", "内容标记为保密", nil
	}
	units := make([]uint16, len(data)/2)
	for index := range units {
		units[index] = uint16(data[2*index]) | uint16(data[2*index+1])<<8
	}
	return windows.UTF16ToString(units), "", nil
}

// 密码管理器用这些格式要求不记录内容。
var (
	formatExclude = clipboardFormat("ExcludeClipboardContentFromMonitorProcessing")
	formatHistory = clipboardFormat("CanIncludeInClipboardHistory")
	formatCloud   = clipboardFormat("CanUploadToCloudClipboard")
)

func clipboardFormat(name string) uintptr {
	pointer, _ := windows.UTF16PtrFromString(name)
	id, _, _ := registerFormat.Call(uintptr(unsafe.Pointer(pointer)))
	return id
}

// isConfidential 需要先打开剪贴板。
func isConfidential() bool {
	for _, format := range []uintptr{formatHistory, formatCloud} {
		// 内容是一个 DWORD，为 0 时表示不允许。
		if data := clipboardData(format); len(data) >= 4 && data[0]|data[1]|data[2]|data[3] == 0 {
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
