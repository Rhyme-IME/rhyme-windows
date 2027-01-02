package options

import (
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/Rhyme-IME/rhyme-webdav/settings"
)

const wanxiangSchema = `switches:
  - name: emoji
  - name: english
    reset: 1
translator:
  enable_user_dict: true
  enable_completion: true
user_predict:
  custom_classifiers:
    - 个只名
    - 张把件
speller:
  initials: zyx/
  algebra:
    __patch:
      - wanxiang_algebra:/base/全拼
`

func prepare(t *testing.T, custom map[string]string) Paths {
	t.Helper()
	paths := Paths{t.TempDir(), t.TempDir()}
	weasel, err := os.ReadFile("../../resources/weasel.yaml")
	if err != nil {
		t.Fatal(err)
	}
	for name, text := range map[string]string{
		"wanxiang.schema.yaml":           wanxiangSchema,
		"wanxiang_mixedcode.schema.yaml": "speller:\n  algebra:\n    __patch:\n      - wanxiang_algebra:/mixed/混合派生\n      - wanxiang_algebra:/mixed/全拼\n",
		"wanxiang_reverse.schema.yaml":   "speller:\n  algebra:\n    __patch:\n      - wanxiang_algebra:/reverse/全拼\n      - wanxiang_algebra:/reverse/hspzn\n",
		"default.yaml":                   "menu:\n  page_size: 6\nascii_composer:\n  switch_key:\n    Shift_L: commit_code\n    Shift_R: commit_code\n",
		"weasel.yaml":                    string(weasel),
	} {
		if err := os.WriteFile(filepath.Join(paths.Shared, name), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for name, text := range custom {
		if err := os.WriteFile(filepath.Join(paths.User, name), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return paths
}

// change 修改并写入，返回重新读取的选项。
func change(t *testing.T, paths Paths, changes settings.Values) settings.Values {
	t.Helper()
	current, err := Load(paths)
	if err != nil {
		t.Fatal(err)
	}
	files, err := current.Apply(changes)
	if err != nil {
		t.Fatal(err)
	}
	if err := Replace(paths.User, files); err != nil {
		t.Fatal(err)
	}
	if current, err = Load(paths); err != nil {
		t.Fatal(err)
	}
	return current.Values()
}

func text(t *testing.T, paths Paths, name string) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(paths.User, name))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func Test默认值(t *testing.T) {
	current, err := Load(prepare(t, nil))
	if err != nil {
		t.Fatal(err)
	}
	values := current.Values()
	for key, want := range map[string]string{
		"scheme": "全拼", "personal_dictionary": "true", "switch_key": "both", "remembers_mode": "true",
		"renderer": "native", "theme": "system", "layout": "horizontal", "font_size": "14", "hint": "true", "hint_size": "20",
		"page_size": "6", "fuzzy/nl": "false",
	} {
		if values[key] != want {
			t.Errorf("%s 是 %q，应为 %q", key, values[key], want)
		}
	}
}

func Test每一项都能修改并读回(t *testing.T) {
	paths := prepare(t, nil)
	for _, change_ := range []settings.Values{
		{"scheme": "小鹤双拼", "fuzzy/z_zh": "true"},
		{"personal_dictionary": "false", "user_predict": "off"},
		{"switch_key": "left"}, {"switch_key": "right"}, {"switch_key": "none"}, {"switch_key": "both"},
		{"remembers_mode": "false"}, {"remembers_mode": "true"},
		{"theme": "dark"}, {"theme": "light"}, {"layout": "vertical"}, {"font_size": "20"},
		{"renderer": "classic"}, {"font_size": "12"}, {"theme": "system"}, {"renderer": "native"},
		{"hint": "false", "hint_size": "32"},
	} {
		values := change(t, paths, change_)
		for key, want := range change_ {
			if values[key] != want {
				t.Errorf("%s 是 %q，应为 %q", key, values[key], want)
			}
		}
	}
	// 换绘制方式时，字号的单位不同，恢复为默认值。
	if values := change(t, paths, settings.Values{"renderer": "classic"}); values["font_size"] != "11" || values["theme"] != "system" {
		t.Error(values)
	}
}

func Test插件(t *testing.T) {
	paths := prepare(t, map[string]string{"wanxiang.custom.yaml": "# 手写\npatch:\n  translator/enable_completion: false\n"})
	folder := filepath.Join(paths.Shared, "plugins", "smart_english")
	manifest, err := os.ReadFile("../../plugins/smart-english/plugin.json")
	if err != nil {
		t.Fatal(err)
	}
	if err := errors.Join(os.MkdirAll(folder, 0o755), os.WriteFile(filepath.Join(folder, "plugin.json"), manifest, 0o644)); err != nil {
		t.Fatal(err)
	}
	const prefix = "plugin/smart_english/"
	current, err := Load(paths)
	if err != nil {
		t.Fatal(err)
	}
	if values := current.Values(); values[prefix+"enabled"] != "false" || values[prefix+"min_length"] != "5" || values[prefix+"protect_pinyin"] != "true" {
		t.Error(values)
	}
	for _, changes := range []settings.Values{
		{prefix + "enabled": "true"}, {prefix + "enabled": "false"}, {prefix + "enabled": "true", "fuzzy/nl": "true"},
		{prefix + "min_length": "3", prefix + "protect_pinyin": "false"},
		{prefix + "always_english": "api=API cpp=C++ women"}, {prefix + "always_english": "gpt=GPT"}, {prefix + "always_english": ""},
	} {
		values := change(t, paths, changes)
		for key, want := range changes {
			if values[key] != want {
				t.Errorf("%s 是 %q，应为 %q", key, values[key], want)
			}
		}
	}
	got := text(t, paths, "wanxiang.custom.yaml")
	if strings.Count(got, "lua_filter@*smart_english*F") != 1 || !strings.Contains(got, "# 手写\n") || !strings.Contains(got, "enable_completion: false") {
		t.Error(got)
	}
	if current, err = Load(paths); err != nil {
		t.Fatal(err)
	}
	for key, value := range map[string]string{"min_length": "1", "protect_pinyin": "x", "always_english": "a=\"b\""} {
		if _, err := current.Apply(settings.Values{prefix + key: value}); err == nil {
			t.Errorf("%s 应拒绝 %q", key, value)
		}
	}
	// 用户用其他写法改过过滤器时，不修改。
	if err := os.WriteFile(filepath.Join(paths.User, "wanxiang.custom.yaml"), []byte("patch:\n  engine/filters: []\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if current, err = Load(paths); err != nil {
		t.Fatal(err)
	}
	if value, ok := current.Values()[prefix+"enabled"]; ok {
		t.Errorf("不应能修改，得到 %q", value)
	}
}

func Test同步项页面列出全部选项(t *testing.T) {
	data, err := os.ReadFile("../frontend/src/lib/sync-items.ts")
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, match := range regexp.MustCompile(`"([a-z_/]+)"`).FindAllStringSubmatch(string(data), -1) {
		got = append(got, match[1])
	}
	slices.Sort(got)
	if want := settings.Keys(); !slices.Equal(got, want) {
		t.Errorf("得到 %v\n应为 %v", got, want)
	}
}

func Test数字后量词优先(t *testing.T) {
	disable := func(paths Paths) map[string][]byte {
		t.Helper()
		current, err := Load(paths)
		if err != nil {
			t.Fatal(err)
		}
		files, err := current.DisableClassifiers()
		if err != nil {
			t.Fatal(err)
		}
		if err := Replace(paths.User, files); err != nil {
			t.Fatal(err)
		}
		return files
	}
	paths := prepare(t, map[string]string{"wanxiang.custom.yaml": "# 手写\npatch:\n  translator/enable_completion: false\n"})
	if values := change(t, paths, nil); values[ClassifierKey] != "true" {
		t.Errorf("万象默认是打开的，得到 %q", values[ClassifierKey])
	}
	if len(disable(paths)) != 1 || change(t, paths, nil)[ClassifierKey] != "false" {
		t.Error("没有设置过时应关闭")
	}
	if values := change(t, paths, settings.Values{ClassifierKey: "true"}); values[ClassifierKey] != "true" {
		t.Error("应能打开")
	}
	if len(disable(paths)) != 0 || !strings.Contains(text(t, paths, "wanxiang.custom.yaml"), "个只名位口") {
		t.Error("用户打开后，再次安装不应关闭")
	}
	if got := text(t, paths, "wanxiang.custom.yaml"); !strings.Contains(got, "# 手写\n") || !strings.Contains(got, "enable_completion: false") {
		t.Error(got)
	}
	// 手写的列表不修改。
	for _, custom := range []string{"patch:\n  user_predict/custom_classifiers:\n    - 个只\n", "patch:\n  user_predict/custom_classifiers/+:\n    - 枚\n"} {
		paths := prepare(t, map[string]string{"wanxiang.custom.yaml": custom})
		if value, ok := change(t, paths, nil)[ClassifierKey]; ok || len(disable(paths)) != 0 {
			t.Errorf("不应修改，得到 %q：\n%s", value, custom)
		}
	}
}

func Test双拼同时修改三个方案(t *testing.T) {
	paths := prepare(t, nil)
	change(t, paths, settings.Values{"scheme": "自然码", "fuzzy/nl": "true"})
	for name, want := range map[string]string{
		"wanxiang.custom.yaml":           "- wanxiang_algebra:/模糊音_nl\n      - wanxiang_algebra:/base/自然码\n",
		"wanxiang_mixedcode.custom.yaml": "- wanxiang_algebra:/mixed/混合派生\n      - wanxiang_algebra:/mixed/自然码\n",
		"wanxiang_reverse.custom.yaml":   "- wanxiang_algebra:/reverse/自然码\n      - wanxiang_algebra:/reverse/hspzn\n",
	} {
		if !strings.Contains(text(t, paths, name), want) {
			t.Errorf("%s：\n%s", name, text(t, paths, name))
		}
	}
}

func Test保留手写的内容(t *testing.T) {
	paths := prepare(t, map[string]string{
		"weasel.custom.yaml":  "# 我的皮肤\npatch:\n  style/font_point: 18  # 大一点\n  style/margin: 3\n",
		"default.custom.yaml": "patch:\n  ascii_composer/switch_key/Shift_L: inline_ascii\n",
	})
	change(t, paths, settings.Values{"font_size": "16", "switch_key": "left"})
	got := text(t, paths, "weasel.custom.yaml")
	for _, want := range []string{"# 我的皮肤\n", "style/font_point: 16  # 大一点\n", "style/margin: 3\n"} {
		if !strings.Contains(got, want) {
			t.Errorf("缺少 %q：\n%s", want, got)
		}
	}
	if got := text(t, paths, "default.custom.yaml"); !strings.Contains(got, "Shift_L: inline_ascii") || !strings.Contains(got, "Shift_R: noop") {
		t.Error(got)
	}
}

func Test无法识别的写法不能修改(t *testing.T) {
	paths := prepare(t, map[string]string{
		"weasel.custom.yaml":           "patch:\n  style/color_scheme: my_scheme\n",
		"wanxiang_reverse.custom.yaml": "patch:\n  speller/algebra:\n    - xform/a/b/\n",
		"default.custom.yaml":          "patch:\n  ascii_composer: {}\n",
	})
	current, err := Load(paths)
	if err != nil {
		t.Fatal(err)
	}
	values := current.Values()
	for _, key := range []string{"scheme", "renderer", "theme", "font_size", "switch_key"} {
		if value, ok := values[key]; ok {
			t.Errorf("%s 不应能修改，得到 %q", key, value)
		}
		if _, err := current.Apply(settings.Values{key: "x"}); err == nil {
			t.Errorf("%s 应返回错误", key)
		}
	}
	if _, ok := values["fuzzy/nl"]; !ok {
		t.Error("模糊音不受其他方案影响")
	}
}

func Test写入失败时恢复(t *testing.T) {
	directory := t.TempDir()
	path := filepath.Join(directory, "a")
	if err := os.WriteFile(path, nil, 0o644); err != nil {
		t.Fatal(err)
	}
	// 目标是非空目录，无法替换。
	if err := os.MkdirAll(filepath.Join(directory, "b", "c"), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := Replace(directory, map[string][]byte{"a": []byte("new"), "b": []byte("new")}); err == nil {
		t.Fatal("应返回错误")
	}
	if data, err := os.ReadFile(path); err != nil || len(data) != 0 {
		t.Error("应恢复为原来的空文件", string(data), err)
	}
}
