package main

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/Rhyme-IME/rhyme-webdav/mirror"
)

// copier 像普通程序一样复制，随后立即粘贴，都不重试，输出两者失败的次数。
// WinForms、WPF 和 PowerShell 都用 OleSetClipboard 加 OleFlushClipboard，其间被别人打开就会失败。
const copier = `
Add-Type -AssemblyName System.Windows.Forms
Add-Type 'using System; using System.Runtime.InteropServices; public static class Raw { [DllImport("user32.dll")] public static extern bool OpenClipboard(IntPtr w); [DllImport("user32.dll")] public static extern bool CloseClipboard(); }'
$copy = 0; $paste = 0
foreach ($i in 1..COUNT) {
  try { [Windows.Forms.Clipboard]::SetDataObject("text $i", $true, 0, 0) } catch { $copy++ }
  if ([Raw]::OpenClipboard([IntPtr]::Zero)) { [void][Raw]::CloseClipboard() } else { $paste++ }
  Start-Sleep -Milliseconds 120
}
"$copy $paste"`

func runCopier(t *testing.T, count int) (copyFailures, pasteFailures int) {
	t.Helper()
	output, err := exec.Command("powershell.exe", "-NoProfile", "-STA", "-Command", strings.ReplaceAll(copier, "COUNT", strconv.Itoa(count))).CombinedOutput()
	fields := strings.Fields(string(output))
	if err != nil || len(fields) != 2 {
		t.Fatalf("复制程序出错：%v %s", err, output)
	}
	copyFailures, _ = strconv.Atoi(fields[0])
	pasteFailures, _ = strconv.Atoi(fields[1])
	return
}

// clipboardServer 是只保存一个文件的服务端，支持等待更新。
type clipboardServer struct {
	mutex   sync.Mutex
	changed chan struct{}
	text    string
	version int
	uploads []string
}

func (s *clipboardServer) put(text string) {
	s.mutex.Lock()
	defer s.mutex.Unlock()
	s.text = text
	s.version++
	close(s.changed)
	s.changed = make(chan struct{})
}

func (s *clipboardServer) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.Method == http.MethodPut {
		data, _ := io.ReadAll(r.Body)
		s.mutex.Lock()
		s.uploads = append(s.uploads, string(data))
		s.mutex.Unlock()
		s.put(string(data))
		w.WriteHeader(http.StatusNoContent)
		return
	}
	w.Header().Set("Preference-Applied", "wait=45")
	for {
		s.mutex.Lock()
		text, version, changed := s.text, s.version, s.changed
		s.mutex.Unlock()
		tag := strconv.Quote(strconv.Itoa(version))
		if version > 0 && r.Header.Get("If-None-Match") != tag {
			w.Header().Set("ETag", tag)
			io.WriteString(w, text)
			return
		}
		select {
		case <-changed:
		case <-r.Context().Done():
			return
		}
	}
}

func startWatcher(t *testing.T) (*clipboardWatcher, *clipboardServer) {
	t.Helper()
	handler := &clipboardServer{changed: make(chan struct{})}
	server := httptest.NewServer(handler)
	client, err := mirror.NewClient(server.URL, "rime", "test")
	if err != nil {
		t.Fatal(err)
	}
	watcher := &clipboardWatcher{copied: make(chan mirror.Copied, 1)}
	ready, finished := make(chan error, 1), make(chan struct{})
	go func() { defer close(finished); watcher.run(ready) }()
	if err := <-ready; err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	clipboard := mirror.Clipboard{Client: client, Remote: []string{"sync"}, StatePath: filepath.Join(t.TempDir(), "state.json")}
	go func() {
		defer close(done)
		clipboard.Run(ctx, clipboardInterval, watcher.copied, watcher.write, func(error) {})
	}()
	t.Cleanup(func() {
		cancel()
		<-done
		postMessage.Call(watcher.window, messageClose, 0, 0)
		<-finished
		server.CloseClientConnections()
		server.Close()
	})
	time.Sleep(300 * time.Millisecond)
	return watcher, handler
}

func Test监听不妨碍复制和粘贴(t *testing.T) {
	const count = 100
	copyBefore, pasteBefore := runCopier(t, count)
	_, handler := startWatcher(t)
	copyAfter, pasteAfter := runCopier(t, count)
	time.Sleep(time.Second)
	handler.mutex.Lock()
	uploads := len(handler.uploads)
	handler.mutex.Unlock()
	t.Logf("不同步：复制失败 %d，粘贴失败 %d；同步：复制失败 %d，粘贴失败 %d，上传 %d 次（共 %d 次复制）", copyBefore, pasteBefore, copyAfter, pasteAfter, uploads, count)
	if copyAfter > copyBefore || pasteAfter > pasteBefore {
		t.Error("同步剪贴板时，其他程序复制或粘贴失败")
	}
}

// RustDesk 也会把复制的内容送到另一台设备，那台设备再上传一次，可能晚于本机下一次复制。
func Test迟到的旧内容不覆盖新复制的(t *testing.T) {
	watcher, handler := startWatcher(t)
	set := func(text string) {
		t.Helper()
		script := "$ProgressPreference='SilentlyContinue'; Add-Type -AssemblyName System.Windows.Forms; [Windows.Forms.Clipboard]::SetDataObject('" + text + "', $true, 20, 50)"
		if output, err := exec.Command("powershell.exe", "-NoProfile", "-STA", "-Command", script).CombinedOutput(); err != nil {
			t.Fatalf("%v %s", err, output)
		}
	}
	set("first")
	time.Sleep(time.Second)
	set("second")
	time.Sleep(time.Second)
	handler.mutex.Lock()
	if got := fmt.Sprint(handler.uploads); got != "[first second]" {
		t.Errorf("上传了 %s", got)
	}
	handler.mutex.Unlock()
	handler.put("first")
	time.Sleep(800 * time.Millisecond)
	if text, reason := watcher.read(); text != "second" {
		t.Errorf("剪贴板变成了 %q（%s）", text, reason)
	}
	// 其他设备真正的新内容仍要写入，写入后不能再上传。
	handler.put("from phone\nline 2")
	time.Sleep(time.Second)
	if text, reason := watcher.read(); text != "from phone\r\nline 2" {
		t.Errorf("没有写入其他设备的内容：%q（%s）", text, reason)
	}
	// 写入请求到达时，本机刚复制的内容还没有读取，不能丢失。
	set("third")
	handler.put("from phone again")
	time.Sleep(1500 * time.Millisecond)
	if text, reason := watcher.read(); text != "third" {
		t.Errorf("本机刚复制的内容被覆盖：%q（%s）", text, reason)
	}
	handler.mutex.Lock()
	defer handler.mutex.Unlock()
	if got := fmt.Sprint(handler.uploads); got != "[first second third]" {
		t.Errorf("上传了 %s", got)
	}
}
