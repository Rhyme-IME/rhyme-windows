package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"log/slog"
	"maps"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/Rhyme-IME/rhyme-webdav/mirror"
	"github.com/Rhyme-IME/rhyme-webdav/rime"
	"github.com/Rhyme-IME/rhyme-webdav/settings"
	"github.com/Rhyme-IME/rhyme-webdav/typing"
	"github.com/Rhyme-IME/rhyme-windows/app/options"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

const (
	engineWait   = 2 * time.Minute
	mergeTimeout = 5 * time.Minute
	userdbSuffix = ".userdb"
)

// errTyping 表示用户正在打字，操作留到下次。
var errTyping = errors.New("正在打字，已推迟到下次同步")

// outcome 是上次同步的结果。自动同步在后台进行，界面从文件得知结果。
type outcome struct {
	Time      time.Time `json:"time"`
	Text      string    `json:"text"`
	IsFailure bool      `json:"isFailure"`
}

// synchronize 同步词库和设置，并保存结果。
func (e engine) synchronize(ctx context.Context, report func(string)) (outcome, error) {
	began := time.Now()
	text, err := e.runSync(ctx, report)
	result := outcome{Time: time.Now(), Text: text}
	elapsed := time.Since(began).Round(100 * time.Millisecond)
	switch {
	case errors.Is(err, errTyping):
		slog.Info("同步推迟", "原因", err)
		result.Text = err.Error()
	case err != nil:
		slog.Error("同步失败", "错误", err, "用时", elapsed)
		result.Text, result.IsFailure = err.Error(), true
	default:
		slog.Info("同步完成："+text, "用时", elapsed)
	}
	data, encodeErr := json.Marshal(result)
	if encodeErr == nil {
		encodeErr = mirror.WriteFile(e.file("last-sync.json"), data, 0o600)
	}
	if encodeErr != nil {
		slog.Warn("没有保存同步结果", "错误", encodeErr)
	}
	return result, err
}

func (e engine) lastSync() *outcome {
	data, err := os.ReadFile(e.file("last-sync.json"))
	var result outcome
	if err != nil || json.Unmarshal(data, &result) != nil {
		return nil
	}
	return &result
}

func (e engine) runSync(ctx context.Context, report func(string)) (string, error) {
	config, err := e.loadPreferences()
	if err != nil {
		return "", err
	}
	remote, installation, err := e.mirror(config)
	if err != nil {
		return "", err
	}
	ctx, cancel := context.WithTimeout(ctx, 30*time.Minute)
	defer cancel()
	report("正在下载其他设备的词库")
	downloaded, err := remote.Pull(ctx)
	if err != nil {
		return "", fmt.Errorf("下载词库：%w", err)
	}
	// 名称只用于显示，读取失败不影响同步。
	if err := e.refreshName(ctx, remote); err != nil {
		slog.Warn("没有更新本机名称", "错误", err)
	}
	if err := e.merge(ctx, installation, report); err != nil {
		return "", err
	}
	report("正在上传本机词库")
	uploaded, err := remote.Push(ctx)
	if err != nil {
		return "", fmt.Errorf("上传词库：%w", err)
	}
	text := fmt.Sprintf("下载 %d 个词库，上传 %d 个词库", downloaded, uploaded)
	if config.SyncsSettings {
		changed, err := e.syncSettings(ctx, remote, report)
		if err != nil {
			return "", err
		}
		if changed > 0 {
			text += fmt.Sprintf("，更新 %d 项设置", changed)
		}
	}
	return text, nil
}

func (e engine) mirror(config preferences) (*mirror.Mirror, rime.Installation, error) {
	if !config.isConfigured() {
		return nil, rime.Installation{}, errors.New("还没有设置服务器")
	}
	installation, err := rime.ReadInstallation(e.paths.User)
	if err != nil {
		return nil, installation, err
	}
	client, path, err := config.connect()
	if err != nil {
		return nil, installation, err
	}
	return &mirror.Mirror{
		Client: client, Remote: path, Directory: installation.SyncDir, Device: installation.ID,
		StatePath: e.file("sync-state.json"), ExcludedSettings: config.ExcludedSettings,
	}, installation, nil
}

func (e engine) refreshName(ctx context.Context, remote *mirror.Mirror) error {
	name, err := remote.Name(ctx)
	if err != nil {
		return err
	}
	return mirror.WriteFile(e.file("device-name.txt"), []byte(name), 0o600)
}

// merge 让 librime 合并同步目录中的全部快照，再导出本机的。用户开始打字时立即中断。
//
// 中断是安全的：librime 逐条写入，重复合并取较大值，不会累加，下次重新合并即可补全。
func (e engine) merge(ctx context.Context, installation rime.Installation, report func(string)) error {
	report("等待打字停顿")
	if !typing.WaitForPause() {
		return errTyping
	}
	release, err := acquire(engineLock, engineWait)
	if err != nil {
		return err
	}
	defer release()
	report("正在合并词库")
	// 合并的是词库文件，输入法要先放开它们。
	e.pause()
	if err := e.prepareDictionaries(installation); err != nil {
		e.resume()
		return err
	}
	command := e.deployer("/sync")
	if err := command.Start(); err != nil {
		e.resume()
		return err
	}
	done := make(chan error, 1)
	go func() { done <- command.Wait() }()
	ticker := time.NewTicker(typing.Interval)
	defer ticker.Stop()
	expired := time.After(mergeTimeout)
	stop := func(reason error) error {
		command.Process.Kill()
		// 进程可能刚好已经正常结束。
		if <-done == nil {
			return nil
		}
		e.resume()
		// 留下的临时词库会被当成普通词库，下次同步时生成多余的快照。
		if err := os.RemoveAll(filepath.Join(e.paths.User, ".temp"+userdbSuffix)); err != nil {
			slog.Warn("没有清理临时词库", "错误", err)
		}
		return reason
	}
	for {
		select {
		case err := <-done:
			if err != nil {
				e.resume()
				return fmt.Errorf("合并词库失败：%w", err)
			}
			e.warmUp()
			return nil
		case <-ctx.Done():
			return stop(ctx.Err())
		case <-expired:
			return stop(errors.New("没有在规定时间内完成合并"))
		case <-ticker.C:
			if typing.IsActive() {
				if err := stop(errTyping); err != nil {
					return err
				}
				e.warmUp()
				return nil
			}
		}
	}
}

// prepareDictionaries 为其他设备已有的万象词库建立空词库。librime 只合并本机已有的词库，新装的电脑否则收不到。
func (e engine) prepareDictionaries(installation rime.Installation) error {
	devices, err := os.ReadDir(installation.SyncDir)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	for _, name := range []string{"wanxiang", "predict", "en", "sequence"} {
		isFound := slices.ContainsFunc(devices, func(device fs.DirEntry) bool {
			_, err := os.Stat(filepath.Join(installation.SyncDir, device.Name(), name+userdbSuffix+".txt"))
			return err == nil
		})
		if !isFound {
			continue
		}
		if err := os.Mkdir(filepath.Join(e.paths.User, name+userdbSuffix), 0o755); err != nil && !errors.Is(err, fs.ErrExist) {
			return err
		}
	}
	return nil
}

// deployer 准备运行部署程序，不显示控制台窗口。
func (e engine) deployer(argument string) *exec.Cmd {
	command := exec.Command(filepath.Join(e.root, deployerName), argument)
	command.Dir = e.root
	command.SysProcAttr = &syscall.SysProcAttr{CreationFlags: windows.CREATE_NO_WINDOW}
	return command
}

func (e engine) settingsState() string { return e.file("settings-state.json") }

// syncSettings 同步万象设置，返回从其他设备更新的项数。首次同步以网页中选择的设备为准。
func (e engine) syncSettings(ctx context.Context, remote *mirror.Mirror, report func(string)) (int, error) {
	report("正在同步万象设置")
	local, err := e.sharedValues()
	if err != nil {
		return 0, err
	}
	count, err := remote.SyncSettings(ctx, e.settingsState(), local, e.applyShared)
	if err != nil && !errors.Is(err, errTyping) {
		err = fmt.Errorf("同步设置：%w", err)
	}
	return count, err
}

// sharedValues 读取与其他设备共用的选项。状态面板中的开关要等输入法暂停后才写入文件。
func (e engine) sharedValues() (settings.Values, error) {
	if !typing.WaitForPause() {
		return nil, errTyping
	}
	release, err := acquire(engineLock, engineWait)
	if err != nil {
		return nil, err
	}
	defer release()
	e.pause()
	defer e.resume()
	config, err := settings.Load(e.paths.Shared, e.paths.User)
	if err != nil {
		return nil, err
	}
	return config.Values(), nil
}

// applyShared 写入共用的选项并重新部署，失败时恢复原来的文件。
func (e engine) applyShared(changes settings.Values) error {
	if !typing.WaitForPause() {
		return errTyping
	}
	release, err := acquire(engineLock, engineWait)
	if err != nil {
		return err
	}
	defer release()
	e.pause()
	config, err := settings.Load(e.paths.Shared, e.paths.User)
	if err != nil {
		e.resume()
		return err
	}
	files, err := config.Apply(changes)
	if err != nil {
		e.resume()
		return err
	}
	originals := map[string][]byte{}
	for name := range files {
		data, err := os.ReadFile(filepath.Join(e.paths.User, name))
		if err != nil && !errors.Is(err, fs.ErrNotExist) {
			e.resume()
			return err
		}
		originals[name] = data
	}
	if err := options.Replace(e.paths.User, files); err != nil {
		e.resume()
		return err
	}
	if err := e.deploy(); err != nil {
		for name, data := range originals {
			if data == nil {
				err = errors.Join(err, os.Remove(filepath.Join(e.paths.User, name)))
				delete(originals, name)
			}
		}
		return errors.Join(err, options.Replace(e.paths.User, originals), e.deploy())
	}
	e.warmUp()
	slog.Info("已更新万象设置", "项目", slices.Sorted(maps.Keys(changes)))
	return nil
}

// syncedOptions 返回与其他设备一致的选项。从未修改过的初始值没有上传，不算已同步。
func (e engine) syncedOptions(config preferences, values settings.Values) []string {
	result := []string{}
	if !config.isConfigured() || !config.SyncsSettings {
		return result
	}
	for key, item := range e.sharedState() {
		if value, ok := values[key]; ok && item.Time > 0 && item.Value == value && !slices.Contains(config.ExcludedSettings, key) {
			result = append(result, key)
		}
	}
	slices.Sort(result)
	return result
}

// importWeasel 导入原版小狼毫的词频和万象设置。只读取它导出的快照，不打开它的词库：两个程序同时打开会损坏词库。
func (e engine) importWeasel(ctx context.Context, report func(string)) (string, error) {
	source := readValue(registry.CURRENT_USER, `Software\Rime\Weasel`, "RimeUserDir", 0)
	if source == "" {
		source = filepath.Join(os.Getenv("AppData"), "Rime")
	}
	missing := errors.New("没有找到小狼毫导出的词库快照，需要先在小狼毫的菜单中执行一次“用户资料同步”")
	from, err := rime.ReadInstallation(source)
	if err != nil {
		return "", missing
	}
	own, err := rime.ReadInstallation(e.paths.User)
	if err != nil {
		return "", err
	}
	target := filepath.Join(own.SyncDir, "import")
	if err := os.RemoveAll(target); err != nil {
		return "", err
	}
	defer os.RemoveAll(target)
	count := 0
	for _, name := range []string{"wanxiang", "en", "predict", "sequence"} {
		name += userdbSuffix + ".txt"
		data, err := os.ReadFile(filepath.Join(from.SyncDir, from.ID, name))
		if errors.Is(err, fs.ErrNotExist) {
			continue
		}
		if err != nil {
			return "", err
		}
		if err := mirror.WriteFile(filepath.Join(target, name), data, 0o644); err != nil {
			return "", err
		}
		count++
	}
	if count == 0 {
		return "", missing
	}
	if err := e.merge(ctx, own, report); err != nil {
		return "", err
	}
	text := fmt.Sprintf("已导入 %d 个词库", count)
	changed, err := e.importOptions(source, report)
	if err != nil {
		return "", fmt.Errorf("%s，但没有导入设置：%w", text, err)
	}
	if changed > 0 {
		text += fmt.Sprintf("和 %d 项设置", changed)
	}
	slog.Info("从小狼毫导入：" + text)
	return text, nil
}

// importOptions 导入小狼毫中的万象选项，没有安装万象标准版时跳过。
func (e engine) importOptions(source string, report func(string)) (int, error) {
	config, err := settings.Load(source, source)
	if errors.Is(err, settings.ErrNotInstalled) {
		return 0, nil
	}
	if err != nil {
		return 0, err
	}
	report("正在导入设置")
	own, err := e.sharedValues()
	if err != nil {
		return 0, err
	}
	changes := settings.Values{}
	for key, value := range config.Values() {
		if current, ok := own[key]; ok && current != value {
			changes[key] = value
		}
	}
	if len(changes) == 0 {
		return 0, nil
	}
	return len(changes), e.applyShared(changes)
}

// connection 是界面上填写的服务器和账号。
type connection struct {
	Server    string `json:"server"`
	Username  string `json:"username"`
	Password  string `json:"password"`
	Directory string `json:"directory"`
}

// saveConnection 测试连接后保存。密码留空时沿用已保存的。
func (e engine) saveConnection(form connection) error {
	previous, err := e.loadPreferences()
	if err != nil {
		return err
	}
	next := previous
	next.Server, next.Username, next.Directory = strings.TrimSpace(form.Server), strings.TrimSpace(form.Username), strings.TrimSpace(form.Directory)
	switch {
	case form.Password != "":
		if next.Protected, err = protect(form.Password); err != nil {
			return err
		}
	case len(previous.Protected) == 0:
		return errors.New("需要填写密码")
	case previous.Server != next.Server:
		// 已保存的密码只发给原来的服务器。
		return errors.New("更换服务器后需要重新填写密码")
	}
	remote, _, err := e.mirror(next)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if _, err := remote.Client.List(ctx, nil); err != nil {
		return err
	}
	if next.Server != previous.Server || next.Directory != previous.Directory {
		// 原来服务器的状态不再有效。
		if err := e.forgetServer(); err != nil {
			return err
		}
	}
	if err := e.savePreferences(next); err != nil {
		return err
	}
	slog.Info("已连接服务器")
	if err := e.refreshName(ctx, remote); err != nil {
		slog.Warn("没有更新本机名称", "错误", err)
	}
	return nil
}

func (e engine) forgetServer() error {
	for _, path := range []string{e.file("sync-state.json"), e.settingsState(), e.file("device-name.txt"), e.file("last-sync.json")} {
		if err := os.Remove(path); err != nil && !errors.Is(err, fs.ErrNotExist) {
			return err
		}
	}
	return nil
}

// disconnect 停止同步并删除保存的密码，词库不受影响。
func (e engine) disconnect() error {
	config, err := e.loadPreferences()
	if err != nil {
		return err
	}
	config.Server, config.Protected, config.SyncsClipboard = "", nil, false
	if err := errors.Join(e.savePreferences(config), e.forgetServer()); err != nil {
		return err
	}
	slog.Info("已移除服务器账号")
	return nil
}

// rename 修改本机的显示名称，不影响服务器上的目录名。
func (e engine) rename(name string) error {
	name = strings.TrimSpace(name)
	if utf8.RuneCountInString(name) > 40 || strings.ContainsFunc(name, unicode.IsControl) {
		return errors.New("名称不能超过 40 个字符，也不能换行")
	}
	config, err := e.loadPreferences()
	if err != nil {
		return err
	}
	remote, _, err := e.mirror(config)
	if err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if err := remote.SetName(ctx, name); err != nil {
		return err
	}
	return mirror.WriteFile(e.file("device-name.txt"), []byte(name), 0o600)
}

// syncChangedSettings 只同步万象设置，没有改动时不联网，force 为真时总是同步。离开选项页面时调用。
func (e engine) syncChangedSettings(ctx context.Context, force bool, report func(string)) error {
	config, err := e.loadPreferences()
	if err != nil || !config.isConfigured() || !config.SyncsSettings {
		return err
	}
	local, err := settings.Load(e.paths.Shared, e.paths.User)
	if err != nil {
		return err
	}
	values := local.Values()
	saved := e.sharedState()
	isSame := !force && len(saved) > 0
	for key, value := range values {
		if slices.Contains(config.ExcludedSettings, key) {
			continue
		}
		item, ok := saved[key]
		isSame = isSame && ok && item.Value == value
	}
	if isSame {
		return nil
	}
	remote, _, err := e.mirror(config)
	if err != nil {
		return err
	}
	_, err = e.syncSettings(ctx, remote, report)
	return err
}

// sharedState 是上次同步后的万象设置。
func (e engine) sharedState() settings.Items {
	var state struct {
		Items settings.Items `json:"items"`
	}
	data, err := os.ReadFile(e.settingsState())
	if err != nil || json.Unmarshal(data, &state) != nil {
		return nil
	}
	return state.Items
}

// deviceName 返回上次从服务器读到的本机名称。
func (e engine) deviceName() string {
	data, _ := os.ReadFile(e.file("device-name.txt"))
	return strings.TrimSpace(string(data))
}
