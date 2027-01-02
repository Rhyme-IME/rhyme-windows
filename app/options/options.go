// Package options 读写设置界面上的选项。
//
// 界面不另存一份选项，直接读写用户目录中的配置文件，所以手动修改文件、在输入法的状态面板里切换，界面上都能看到。
// 补丁文件只改对应的行，保留注释和其他内容。遇到无法识别的写法时不返回该项，界面显示为不可修改。
package options

import (
	"errors"
	"fmt"
	"io/fs"
	"maps"
	"os"
	"path/filepath"
	"slices"
	"strconv"

	"github.com/Rhyme-IME/rhyme-webdav/settings"
)

// Paths 是输入法的数据目录。
type Paths struct {
	// Shared 存放万象原版文件，不修改。
	Shared string
	User   string
}

// 补丁文件的名称，以及它们修改的文件。
const (
	mixedFile   = "wanxiang_mixedcode"
	reverseFile = "wanxiang_reverse"
	defaultFile = "default"
	weaselFile  = "weasel"
)

// Options 是用户目录中现在的选项。
type Options struct {
	wanxiang  *settings.Config
	documents map[string]*settings.Document
	// own 是不与其他设备同步的选项，包括插件的。
	own map[string]option
}

// Load 读取选项。没有安装万象时返回 settings.ErrNotInstalled。
func Load(paths Paths) (*Options, error) {
	wanxiang, err := settings.Load(paths.Shared, paths.User)
	if err != nil {
		return nil, err
	}
	result := &Options{wanxiang, map[string]*settings.Document{"wanxiang": wanxiang.Document}, pluginOptions(LoadPlugins(paths.Shared))}
	maps.Copy(result.own, local)
	for name, suffix := range map[string]string{mixedFile: ".schema.yaml", reverseFile: ".schema.yaml", defaultFile: ".yaml", weaselFile: ".yaml"} {
		// 用户目录中的同名文件优先，与 librime 一致。
		base := filepath.Join(paths.User, name+suffix)
		if _, err := os.Stat(base); errors.Is(err, fs.ErrNotExist) {
			base = filepath.Join(paths.Shared, name+suffix)
		}
		if result.documents[name], err = settings.LoadDocument(base, filepath.Join(paths.User, customName(name))); err != nil {
			return nil, err
		}
	}
	return result, nil
}

func customName(name string) string { return name + ".custom.yaml" }

// Values 返回可以修改的选项。万象选项的名称与同步用的名称相同，其余见 local。
func (o *Options) Values() settings.Values {
	result := o.wanxiang.Values()
	for key, option := range o.own {
		if value, ok := option.read(o); ok {
			result[key] = value
		}
	}
	return result
}

// Apply 修改选项，返回用户目录中需要写入的文件。结果与预期不符时不返回任何文件。
func (o *Options) Apply(changes settings.Values) (map[string][]byte, error) {
	before := map[string]string{}
	for name, document := range o.documents {
		before[name] = document.Text()
	}
	current := o.Values()
	shared, own := settings.Values{}, settings.Values{}
	for key, value := range changes {
		if _, ok := current[key]; !ok {
			return nil, fmt.Errorf("无法修改选项 %s", key)
		}
		if _, ok := o.own[key]; ok {
			own[key] = value
		} else {
			shared[key] = value
		}
	}
	files, err := o.wanxiang.Apply(shared)
	if err != nil {
		return nil, err
	}
	for _, key := range slices.Sorted(maps.Keys(own)) {
		if !o.own[key].valid(own[key]) {
			return nil, fmt.Errorf("选项 %s 的取值无效", key)
		}
		if err := o.own[key].write(o, own[key]); err != nil {
			return nil, fmt.Errorf("修改选项 %s：%w", key, err)
		}
	}
	after := o.Values()
	for key, value := range changes {
		if after[key] != value {
			return nil, fmt.Errorf("修改后的选项 %s 与预期不符，没有写入", key)
		}
	}
	for name, document := range o.documents {
		if document.Text() != before[name] {
			files[customName(name)] = []byte(document.Text())
		}
	}
	return files, nil
}

// option 说明一项只在本机使用的选项怎样读写。read 的第二个返回值为 false 时，界面不能修改它。
type option struct {
	read  func(*Options) (string, bool)
	write func(*Options, string) error
	valid func(string) bool
}

// Schemes 的名称与 wanxiang_algebra.yaml 一致，只收录主词库、混合编码和反查都支持的方案。与 rhyme-mac 的 Options.Scheme 相同。
var Schemes = []string{"全拼", "自然码", "小鹤双拼", "微软双拼", "搜狗双拼", "智能ABC", "紫光双拼", "拼音加加", "国标双拼"}

// 三个方案的拼写规则必须一致，否则混合编码和反查仍按原来的方案输入。
var schemeRules = map[string]string{"wanxiang": "base/", mixedFile: "mixed/", reverseFile: "reverse/"}

// 候选窗的配色。带有翻页颜色的用微软拼音的布局绘制，其余用小狼毫的，见 IsNativeLayout。
var palettes = map[string][2]string{
	"native":  {"windows_11_light", "windows_11_dark"},
	"classic": {"weasel_light", "weasel_dark"},
}

// 微软拼音的布局以像素为单位，小狼毫的以磅为单位，所以范围不同。
var fontSizes = map[string][2]int{"native": {12, 28}, "classic": {9, 21}}

// DefaultFontSizes 是两种绘制方式的默认字号。
var DefaultFontSizes = map[string]string{"native": "14", "classic": "11"}

var local map[string]option

func init() {
	local = map[string]option{
		"scheme":              {readScheme, writeScheme, oneOf(Schemes...)},
		"personal_dictionary": {readPersonal, writePersonal, isFlag},
		ClassifierKey:         {readClassifiers, writeClassifiers, isFlag},
		"switch_key":          {readSwitchKey, writeSwitchKey, oneOf("both", "left", "right", "none")},
		"remembers_mode": {
			read: func(o *Options) (string, bool) {
				value, ok := o.weasel().Get("global_ascii")
				return strconv.FormatBool(value != "true"), ok
			},
			write: func(o *Options, value string) error {
				return o.weasel().Set("global_ascii", strconv.FormatBool(value != "true"))
			},
			valid: isFlag,
		},
		"renderer": {
			read: func(o *Options) (string, bool) { renderer, _, ok := o.palette(); return renderer, ok },
			write: func(o *Options, value string) error {
				renderer, theme, _ := o.palette()
				if renderer == value {
					return nil
				}
				return errors.Join(o.setPalette(value, theme), o.setFontSize(value, DefaultFontSizes[value]))
			},
			valid: oneOf("native", "classic"),
		},
		"theme": {
			read: func(o *Options) (string, bool) { _, theme, ok := o.palette(); return theme, ok },
			write: func(o *Options, value string) error {
				renderer, _, _ := o.palette()
				return o.setPalette(renderer, value)
			},
			valid: oneOf("system", "light", "dark"),
		},
		"layout": {
			read: func(o *Options) (string, bool) {
				value, ok := o.weasel().Get("style/horizontal")
				if value == "true" {
					return "horizontal", ok
				}
				return "vertical", ok
			},
			write: func(o *Options, value string) error {
				return o.weasel().Set("style/horizontal", strconv.FormatBool(value == "horizontal"))
			},
			valid: oneOf("horizontal", "vertical"),
		},
		"font_size": {
			read: func(o *Options) (string, bool) {
				value, ok := o.weasel().Get("style/font_point")
				_, err := strconv.Atoi(value)
				_, _, known := o.palette()
				return value, ok && err == nil && known
			},
			write: func(o *Options, value string) error {
				renderer, _, _ := o.palette()
				size, _ := strconv.Atoi(value)
				if limits := fontSizes[renderer]; size < limits[0] || size > limits[1] {
					return errors.New("字号超出范围")
				}
				return o.setFontSize(renderer, value)
			},
			valid: func(value string) bool { _, err := strconv.Atoi(value); return err == nil },
		},
		// 关闭后，切换简繁等选项时也不提示。
		"hint": {
			read: func(o *Options) (string, bool) {
				value, ok := o.weasel().Get("show_notifications")
				return value, ok && isFlag(value)
			},
			write: func(o *Options, value string) error { return o.weasel().Set("show_notifications", value) },
			valid: isFlag,
		},
		// 微软拼音的布局不使用最小高度，用它保存提示的大小，见 NativeLayout.cpp。
		"hint_size": {
			read: func(o *Options) (string, bool) {
				value, ok := o.weasel().Get("style/layout/min_height")
				if value == "0" || value == "" {
					value = "20"
				}
				return value, ok
			},
			write: func(o *Options, value string) error { return o.weasel().Set("style/layout/min_height", value) },
			valid: oneOf("16", "20", "32"),
		},
	}
}

func oneOf(values ...string) func(string) bool {
	return func(value string) bool { return slices.Contains(values, value) }
}

var isFlag = oneOf("true", "false")

func (o *Options) weasel() *settings.Document { return o.documents[weaselFile] }

func readScheme(o *Options) (string, bool) {
	scheme, ok := o.wanxiang.Rule(schemeRules["wanxiang"], Schemes)
	for name, prefix := range schemeRules {
		_, known := o.documents[name].Rule(prefix, Schemes)
		ok = ok && known
	}
	return scheme, ok
}

func writeScheme(o *Options, value string) error {
	for name, prefix := range schemeRules {
		if err := o.documents[name].SetRule(prefix, Schemes, value); err != nil {
			return err
		}
	}
	return nil
}

var personalPaths = []string{"translator/enable_user_dict", "wanxiang_english/enable_user_dict"}

// 没有写明时，librime 默认使用个人词库。
func readPersonal(o *Options) (string, bool) {
	value, ok := o.wanxiang.Get(personalPaths[0])
	_, known := o.wanxiang.Get(personalPaths[1])
	return strconv.FormatBool(value != "false"), ok && known
}

func writePersonal(o *Options, value string) error {
	for _, path := range personalPaths {
		if err := o.wanxiang.Set(path, value); err != nil {
			return err
		}
	}
	return nil
}

// ClassifierKey 是“数字后量词优先”的名称，与同步用的相同。由万象的上下文功能实现，关闭上下文时不起作用。
const ClassifierKey = "number_classifiers"

// 没有写明时，万象是打开的，但不参与同步，所以读写与 settings 包的不同。默认关闭由 DisableClassifiers 完成。
func readClassifiers(o *Options) (string, bool) {
	if !o.wanxiang.IsCustom(settings.ClassifierPath) {
		return "true", true
	}
	value, ok := o.wanxiang.Get(settings.ClassifierPath)
	return strconv.FormatBool(value != ""), ok
}

func writeClassifiers(o *Options, value string) error {
	return o.wanxiang.SetClassifiers(value == "true")
}

// DisableClassifiers 在用户没有设置过时关闭“数字后量词优先”，返回需要写入的文件。
func (o *Options) DisableClassifiers() (map[string][]byte, error) {
	if o.wanxiang.IsCustom(settings.ClassifierPath) {
		return nil, nil
	}
	return o.Apply(settings.Values{ClassifierKey: "false"})
}

var shiftPaths = map[string]string{"left": "ascii_composer/switch_key/Shift_L", "right": "ascii_composer/switch_key/Shift_R"}

func readSwitchKey(o *Options) (string, bool) {
	left, leftOK := o.documents[defaultFile].Get(shiftPaths["left"])
	right, rightOK := o.documents[defaultFile].Get(shiftPaths["right"])
	ok := leftOK && rightOK
	switch {
	case isSwitch(left) && isSwitch(right):
		return "both", ok
	case isSwitch(left):
		return "left", ok
	case isSwitch(right):
		return "right", ok
	}
	return "none", ok
}

func isSwitch(action string) bool { return action != "" && action != "noop" }

func writeSwitchKey(o *Options, value string) error {
	document := o.documents[defaultFile]
	for side, path := range shiftPaths {
		current, _ := document.Get(path)
		isOn := value == "both" || value == side
		if isOn == isSwitch(current) {
			// 保留用户选择的切换方式，例如 inline_ascii。
			continue
		}
		action := "noop"
		if isOn {
			action = "commit_code"
		}
		if err := document.Set(path, action); err != nil {
			return err
		}
	}
	return nil
}

// palette 由浅色和深色时的配色判断绘制方式和颜色，用户换成其他配色时返回 false。
func (o *Options) palette() (renderer, theme string, ok bool) {
	light, lightOK := o.weasel().Get("style/color_scheme")
	dark, darkOK := o.weasel().Get("style/color_scheme_dark")
	if !lightOK || !darkOK {
		return "", "", false
	}
	for renderer, names := range palettes {
		switch [2]string{light, dark} {
		case names:
			return renderer, "system", true
		case [2]string{names[0], names[0]}:
			return renderer, "light", true
		case [2]string{names[1], names[1]}:
			return renderer, "dark", true
		}
	}
	return "", "", false
}

func (o *Options) setPalette(renderer, theme string) error {
	names := palettes[renderer]
	light, dark := names[0], names[1]
	switch theme {
	case "light":
		dark = light
	case "dark":
		light = dark
	}
	return errors.Join(o.weasel().Set("style/color_scheme", light), o.weasel().Set("style/color_scheme_dark", dark))
}

// setFontSize 同时修改编号和注释的字号，保持原来的差别。
func (o *Options) setFontSize(renderer, value string) error {
	size, err := strconv.Atoi(value)
	if err != nil {
		return err
	}
	label, comment := size+1, size-2
	if renderer == "classic" {
		label, comment = size, size-1
	}
	return errors.Join(
		o.weasel().Set("style/font_point", value),
		o.weasel().Set("style/label_font_point", strconv.Itoa(label)),
		o.weasel().Set("style/comment_font_point", strconv.Itoa(comment)),
	)
}
