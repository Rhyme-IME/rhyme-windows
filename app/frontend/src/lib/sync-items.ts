/** “同步项”页面的内容，名称和顺序与“输入”“候选”两页一致。必须包含 rhyme-webdav 的 settings.Keys()，由 options_test.go 检查。 */
export type SyncItem = { title: string; keys: string[] }

const item = (title: string, ...keys: string[]): SyncItem => ({ title, keys })

export const inputItems: SyncItem[] = [
  // 10 组模糊音作为一个整体。
  item("模糊音", "fuzzy/z_zh", "fuzzy/c_ch", "fuzzy/s_sh", "fuzzy/nl", "fuzzy/hf", "fuzzy/rl", "fuzzy/ry", "fuzzy/kg", "fuzzy/en_eng", "fuzzy/in_ing"),
  item("按键纠错", "correction"), item("长词补全", "completion"), item("“/”直接上屏", "slash_commit"),
  item("混合编码词库", "mixedcode"), item("混合编码自动补全", "mixedcode_completion"),
  item("英文候选", "english"), item("显示中文翻译", "english_chinese"), item("自动加空格", "english_spacing"),
]

export const candidateItems: SyncItem[] = [
  item("每页候选数", "page_size"), item("文字", "script"), item("表情候选", "emoji"), item("拼音显示声调", "tone_display"), item("隐藏生僻字", "charset_filter"),
  item("上下文", "user_predict"), item("参考的上文长度", "max_context_length"), item("数字后量词优先", "number_classifiers"),
  item("使用语法模型排序", "contextual_suggestions"), item("退格重打时交换候选", "fallback_reorder"),
]

export const syncItems = [...inputItems, ...candidateItems]
