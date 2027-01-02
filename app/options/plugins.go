package options

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

// Plugin 是随程序内置的插件，清单 plugin.json 由插件仓库提供，iOS、Mac 和 Windows 读取同一份。
type Plugin struct {
	// ID 也是方案中的配置段名称。
	ID      string `json:"id"`
	Name    string `json:"name"`
	Version string `json:"version"`
	Summary string `json:"summary"`
	Schema  string `json:"schema"`
	Filter  string `json:"filter"`
	// Replaces 是启用后由插件代替的万象开关。
	Replaces []string       `json:"replaces"`
	Options  []PluginOption `json:"options"`
}

// PluginOption 是插件的一个选项。Kind 为 flag、number 或 words。
type PluginOption struct {
	Key         string `json:"key"`
	Kind        string `json:"kind"`
	Title       string `json:"title"`
	Detail      string `json:"detail"`
	Placeholder string `json:"placeholder"`
	Default     string `json:"default"`
	Min         int    `json:"min"`
	Max         int    `json:"max"`
}

// 最后一个过滤器是去重，插件必须排在它前面。
const filterPath = "engine/filters/@before last"

// LoadPlugins 读取内置的插件，读不出的直接跳过。只支持万象主方案的插件。
func LoadPlugins(shared string) []Plugin {
	result := []Plugin{}
	files, _ := filepath.Glob(filepath.Join(shared, "plugins", "*", "plugin.json"))
	for _, file := range files {
		data, err := os.ReadFile(file)
		var plugin Plugin
		if err == nil && json.Unmarshal(data, &plugin) == nil && plugin.ID != "" && plugin.Schema == "wanxiang" {
			result = append(result, plugin)
		}
	}
	return result
}

// pluginOptions 返回插件的开关和选项，名称为 plugin/<插件>/<选项>。
func pluginOptions(plugins []Plugin) map[string]option {
	result := map[string]option{}
	for _, plugin := range plugins {
		result["plugin/"+plugin.ID+"/enabled"] = option{
			read: func(o *Options) (string, bool) {
				filter, ok := o.wanxiang.Get(filterPath)
				if !ok || filter != "" && filter != plugin.Filter {
					// 用户用其他写法改过过滤器，不猜测。
					return "", false
				}
				value, ok := o.wanxiang.Get(plugin.ID + "/enabled")
				return strconv.FormatBool(filter != "" && value != "false"), ok
			},
			// 关闭时保留注册，由插件自己停用：补丁文件只改对应的行，不删除。
			write: func(o *Options, value string) error {
				if value == "true" {
					if err := o.wanxiang.Set(filterPath, plugin.Filter); err != nil {
						return err
					}
				}
				return o.wanxiang.Set(plugin.ID+"/enabled", value)
			},
			valid: isFlag,
		}
		for _, item := range plugin.Options {
			path := plugin.ID + "/" + item.Key
			result["plugin/"+path] = option{
				read: func(o *Options) (string, bool) {
					value, ok := o.wanxiang.Get(path)
					if ok && value == "" {
						value = item.Default
					}
					return value, ok && item.valid(value)
				},
				write: func(o *Options, value string) error {
					if !item.valid(value) {
						return errors.New("取值无效")
					}
					return o.wanxiang.Set(path, value)
				},
				valid: item.valid,
			}
		}
	}
	return result
}

func (o PluginOption) valid(value string) bool {
	switch o.Kind {
	case "flag":
		return isFlag(value)
	case "number":
		number, err := strconv.Atoi(value)
		return err == nil && number >= o.Min && number <= o.Max && strconv.Itoa(number) == value
	case "words":
		// 引号、反斜杠和换行在补丁文件中需要转义，之后无法逐行修改。
		return !strings.ContainsAny(value, "\"\\\r\n\t")
	}
	return false
}
