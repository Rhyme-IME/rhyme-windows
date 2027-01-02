package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strings"
	"time"
	"unsafe"

	"github.com/Rhyme-IME/rhyme-webdav/mirror"
	"golang.org/x/sys/windows"
)

// preferences 是同步和更新的设置，保存在 settings.json，由设置界面写入，后台程序读取。输入选项不在这里。
type preferences struct {
	Server    string `json:"server"`
	Username  string `json:"username"`
	Directory string `json:"directory"`
	// Protected 是用 DPAPI 加密的密码，只有当前 Windows 用户能解密。
	Protected      []byte `json:"protected,omitempty"`
	AutoSync       bool   `json:"autoSync"`
	SyncsSettings  bool   `json:"syncsSettings"`
	SyncsClipboard bool   `json:"syncsClipboard"`
	AutoUpdate     bool   `json:"autoUpdate"`
	// ExcludedSettings 是本机不同步的选项。不包含的才会同步，所以以后新增的选项也默认同步。
	ExcludedSettings []string `json:"excludedSettings,omitempty"`
}

func (p preferences) isConfigured() bool { return p.Server != "" }

func (e engine) file(name string) string { return filepath.Join(e.home, name) }

func (e engine) loadPreferences() (preferences, error) {
	result := preferences{Directory: "Rime/sync", AutoSync: true}
	data, err := os.ReadFile(e.file("settings.json"))
	if errors.Is(err, fs.ErrNotExist) {
		return result, nil
	}
	if err == nil {
		err = json.Unmarshal(data, &result)
	}
	if err != nil {
		return result, fmt.Errorf("无法读取 settings.json：%w", err)
	}
	return result, nil
}

func (e engine) savePreferences(value preferences) error {
	data, err := json.MarshalIndent(value, "", "  ")
	if err != nil {
		return err
	}
	return mirror.WriteFile(e.file("settings.json"), data, 0o600)
}

// connect 返回 WebDAV 客户端和同步目录。
func (p preferences) connect() (*mirror.Client, []string, error) {
	password, err := unprotect(p.Protected)
	if err != nil {
		return nil, nil, fmt.Errorf("无法读取保存的密码，需要重新填写：%w", err)
	}
	client, err := mirror.NewClient(p.Server, p.Username, password)
	if err != nil {
		return nil, nil, err
	}
	remote, err := mirror.SplitRemote(p.Directory)
	return client, remote, err
}

func protect(password string) ([]byte, error) {
	return dpapi([]byte(password), func(in, out *windows.DataBlob) error {
		return windows.CryptProtectData(in, nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, out)
	})
}

func unprotect(protected []byte) (string, error) {
	plain, err := dpapi(protected, func(in, out *windows.DataBlob) error {
		return windows.CryptUnprotectData(in, nil, nil, 0, nil, windows.CRYPTPROTECT_UI_FORBIDDEN, out)
	})
	return string(plain), err
}

func dpapi(input []byte, call func(in, out *windows.DataBlob) error) ([]byte, error) {
	if len(input) == 0 {
		return nil, errors.New("密码为空")
	}
	in := windows.DataBlob{Size: uint32(len(input)), Data: &input[0]}
	var out windows.DataBlob
	if err := call(&in, &out); err != nil {
		return nil, err
	}
	defer windows.LocalFree(windows.Handle(unsafe.Pointer(out.Data)))
	return append([]byte(nil), unsafe.Slice(out.Data, out.Size)...), nil
}

// 设置界面和后台程序是两个进程，用命名的互斥体协调。
const (
	// taskLock 保证同一时间只有一项同步或更新。
	taskLock = "task"
	// engineLock 在修改配置、合并和部署期间持有：部署程序同时只能运行一个，合并时遇到另一个会弹出提示框。
	engineLock = "engine"
	// backgroundLock 由后台程序一直持有。
	backgroundLock = "background"
)

var errBusy = errors.New("正在进行另一项操作，请稍后再试")

// acquire 取得锁，最多等待 wait。只看互斥体是否存在，不看所有权，所以可以在其他线程释放。
func acquire(name string, wait time.Duration) (release func(), err error) {
	pointer, err := windows.UTF16PtrFromString(`Local\rime-windows-` + name)
	if err != nil {
		return nil, err
	}
	for deadline := time.Now().Add(wait); ; time.Sleep(100 * time.Millisecond) {
		handle, err := windows.CreateMutex(nil, false, pointer)
		if err == nil {
			return func() { windows.CloseHandle(handle) }, nil
		}
		if handle != 0 {
			windows.CloseHandle(handle)
		}
		// 安装程序以管理员身份启动的进程持有时，返回拒绝访问。
		if !errors.Is(err, windows.ERROR_ALREADY_EXISTS) && !errors.Is(err, windows.ERROR_ACCESS_DENIED) {
			return nil, err
		}
		if time.Now().After(deadline) {
			return nil, errBusy
		}
	}
}

// isRunning 判断当前会话中是否有指定名称的程序。
func isRunning(program string) bool {
	snapshot, err := windows.CreateToolhelp32Snapshot(windows.TH32CS_SNAPPROCESS, 0)
	if err != nil {
		return false
	}
	defer windows.CloseHandle(snapshot)
	entry := windows.ProcessEntry32{}
	entry.Size = uint32(unsafe.Sizeof(entry))
	for err = windows.Process32First(snapshot, &entry); err == nil; err = windows.Process32Next(snapshot, &entry) {
		if strings.EqualFold(windows.UTF16ToString(entry.ExeFile[:]), program) {
			return true
		}
	}
	return false
}
