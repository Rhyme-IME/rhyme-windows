package main

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

// trialCommand 是试运行子进程的参数，后面依次是 rime.dll、万象目录和临时的用户目录。
const trialCommand = "--trial"

// tryWanxiang 在单独的进程和临时目录中部署新版本的万象并试打。librime 每个进程只能有一个实例，也不能影响正在使用的词库。
func (e engine) tryWanxiang(ctx context.Context, shared string) error {
	directory := filepath.Join(e.home, "trial")
	if err := os.RemoveAll(directory); err != nil {
		return err
	}
	defer os.RemoveAll(directory)
	if err := copyPatches(e.paths.User, directory); err != nil {
		return err
	}
	program, err := os.Executable()
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(ctx, 3*time.Minute)
	defer cancel()
	output, err := exec.CommandContext(ctx, program, trialCommand, filepath.Join(e.root, "rime.dll"), shared, directory).Output()
	if err == nil {
		return nil
	}
	reason := strings.TrimSpace(string(output))
	if reason == "" {
		reason = err.Error()
	}
	return fmt.Errorf("新版本试运行失败，继续使用原来的版本：%s", reason)
}

// copyPatches 复制用户的配置，试运行才能发现它们与新版本不兼容。
func copyPatches(user, directory string) error {
	if err := os.MkdirAll(directory, 0o755); err != nil {
		return err
	}
	files, err := filepath.Glob(filepath.Join(user, "*.yaml"))
	if err != nil {
		return err
	}
	for _, file := range files {
		name := filepath.Base(file)
		if name == "installation.yaml" || name == "user.yaml" {
			continue
		}
		data, err := os.ReadFile(file)
		if err != nil {
			return err
		}
		if err := os.WriteFile(filepath.Join(directory, name), data, 0o644); err != nil {
			return err
		}
	}
	return nil
}

// runTrial 是子进程的入口，不能使用的原因写入标准输出。
func runTrial(arguments []string, output io.Writer) int {
	err := errors.New("参数不正确")
	if len(arguments) == 3 {
		err = trial(arguments[0], arguments[1], arguments[2])
	}
	if err != nil {
		fmt.Fprintln(output, err)
		return 1
	}
	return 0
}

// RimeApi 中函数的序号，第 0 项是 data_size。与 rime_api.h 一致，librime 只在末尾增加函数。
const (
	apiSetup            = 1
	apiSetHandler       = 2
	apiInitialize       = 3
	apiFinalize         = 4
	apiStartMaintenance = 5
	apiJoinMaintenance  = 7
	apiCreateSession    = 14
	apiProcessKey       = 19
	apiGetContext       = 24
	apiFreeContext      = 25
	apiGetSchema        = 34
	apiSelectSchema     = 35
	apiSchemaOpen       = 36
	apiConfigClose      = 38
	apiConfigGetString  = 43
	apiCount            = 44
)

type rimeTraits struct {
	size                                       int32
	shared, user, name, codeName, version, app *byte
	modules                                    **byte
	logLevel                                   int32
	logs, prebuilt, staging                    *byte
}

type rimeCandidate struct {
	text, comment *byte
	reserved      uintptr
}

type rimeContext struct {
	size                                    int32
	length, cursor, start, end              int32
	preedit                                 *byte
	pageSize, page, isLast, selected, count int32
	candidates                              *rimeCandidate
	keys, preview                           *byte
	labels                                  **byte
}

// 界面需要的配置，万象改名时在试运行中发现。与 rhyme-mac 的 Engine.required 一致。
// 量词列表不在其中：关闭“数字后量词优先”时用户的补丁会把它留空，试运行会误以为缺少。
var requiredSettings = []string{
	"menu/page_size", "speller/initials", "translator/enable_completion", "translator/contextual_suggestions",
	"wanxiang_english/english_spacing", "wanxiang_mixedcode/enable_completion", "user_predict/max_context_length",
}

func trial(library, shared, user string) error {
	dll, err := windows.LoadDLL(library)
	if err != nil {
		return err
	}
	entry, err := dll.FindProc("rime_get_api")
	if err != nil {
		return err
	}
	address, _, _ := entry.Call()
	if address == 0 {
		return errors.New("无法使用 librime")
	}
	api := *(**[apiCount]uintptr)(unsafe.Pointer(&address))
	call := func(index int, arguments ...uintptr) uintptr {
		result, _, _ := syscall.SyscallN(api[index], arguments...)
		return result
	}
	text := func(value string) *byte { pointer, _ := windows.BytePtrFromString(value); return pointer }
	logs := filepath.Join(user, "logs")
	if err := os.MkdirAll(logs, 0o755); err != nil {
		return err
	}
	traits := &rimeTraits{
		shared: text(shared), user: text(user), prebuilt: text(shared), logs: text(logs), logLevel: 2,
		// 万象的脚本用它判断前端，与 WEASEL_CODE_NAME 一致。
		name: text("Rhyme"), codeName: text("Weasel"), version: text(version), app: text("rime.trial"),
	}
	traits.size = int32(unsafe.Sizeof(*traits)) - 4
	pointer := uintptr(unsafe.Pointer(traits))
	call(apiSetup, pointer)
	isFailed := false
	handler := windows.NewCallback(func(_, _ uintptr, kind, value *byte) uintptr {
		if windows.BytePtrToString(kind) == "deploy" && windows.BytePtrToString(value) == "failure" {
			isFailed = true
		}
		return 0
	})
	call(apiSetHandler, handler, 0)
	call(apiInitialize, pointer)
	defer call(apiFinalize)
	call(apiStartMaintenance, 1)
	call(apiJoinMaintenance)
	if isFailed {
		return errors.New("部署失败")
	}

	schema := text("wanxiang")
	session := call(apiCreateSession)
	if session == 0 {
		return errors.New("无法开始输入")
	}
	call(apiSelectSchema, session, uintptr(unsafe.Pointer(schema)))
	current := make([]byte, 64)
	call(apiGetSchema, session, uintptr(unsafe.Pointer(&current[0])), uintptr(len(current)))
	if windows.ByteSliceToString(current) != "wanxiang" {
		return errors.New("没有万象拼音标准版")
	}
	// “ni”在全拼和各种双拼里都是“你”。
	for _, key := range "ni" {
		call(apiProcessKey, session, uintptr(key), 0)
	}
	if !hasCandidate(call, session, "你") {
		return errors.New("无法正常输入")
	}
	var config uintptr
	if call(apiSchemaOpen, uintptr(unsafe.Pointer(schema)), uintptr(unsafe.Pointer(&config))) == 0 {
		return errors.New("无法读取方案")
	}
	defer call(apiConfigClose, uintptr(unsafe.Pointer(&config)))
	var missing []string
	for _, name := range requiredSettings {
		if call(apiConfigGetString, uintptr(unsafe.Pointer(&config)), uintptr(unsafe.Pointer(text(name)))) == 0 {
			missing = append(missing, name)
		}
	}
	if len(missing) > 0 {
		return fmt.Errorf("缺少界面需要的配置：%s", strings.Join(missing, "、"))
	}
	return nil
}

func hasCandidate(call func(int, ...uintptr) uintptr, session uintptr, want string) bool {
	content := &rimeContext{}
	content.size = int32(unsafe.Sizeof(*content)) - 4
	if call(apiGetContext, session, uintptr(unsafe.Pointer(content))) == 0 {
		return false
	}
	defer call(apiFreeContext, uintptr(unsafe.Pointer(content)))
	if content.candidates == nil {
		return false
	}
	for _, candidate := range unsafe.Slice(content.candidates, content.count) {
		if windows.BytePtrToString(candidate.text) == want {
			return true
		}
	}
	return false
}
