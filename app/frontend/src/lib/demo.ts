import type { Api, State, Status } from "./api"

/** 演示数据。地址带 ?locked 时，模拟由手写配置决定的选项；带 ?fail 时，模拟部署失败。 */
const query = new URLSearchParams(location.search)

const state: State = {
  values: {
    scheme: "全拼", personal_dictionary: "true", switch_key: "both", remembers_mode: "true",
    renderer: "native", theme: "system", layout: "horizontal", font_size: "14", hint: "true", hint_size: "20",
    correction: "false", completion: "true", slash_commit: "false", mixedcode: "true", mixedcode_completion: "true",
    english: "true", english_chinese: "false", english_spacing: "smart", page_size: "6", script: "s2s",
    emoji: "false", tone_display: "false", charset_filter: "false", user_predict: "reorder", max_context_length: "8",
    contextual_suggestions: "false", fallback_reorder: "false",
    "plugin/smart_english/enabled": "true", "plugin/smart_english/min_length": "5", "plugin/smart_english/protect_pinyin": "true",
    "plugin/smart_english/always_chinese": "", "plugin/smart_english/always_english": "api=API",
    ...Object.fromEntries(["z_zh", "c_ch", "s_sh", "nl", "hf", "rl", "ry", "kg", "en_eng", "in_ing"].map((name) => [`fuzzy/${name}`, "false"])),
  },
  problem: query.has("broken") ? "weasel.custom.yaml：格式错误：yaml: line 3: mapping values are not allowed in this context" : "",
  version: "0.1.0", wanxiang: "18.4.3", hasModel: false,
  plugins: [{
    id: "smart_english", name: "智能英文", version: "0.1.0", replaces: ["english"],
    summary: "中文模式下输入完整的英文单词时，把它放在首选，例如 windows 得到 Windows。能拼成完整拼音的输入保持中文。仅用于全拼。",
    options: [
      { key: "min_length", kind: "number", title: "最短长度", detail: "少于这个字母数时不查英文", placeholder: "", default: "5", min: 2, max: 12 },
      { key: "protect_pinyin", kind: "flag", title: "完整拼音保护", detail: "women、shanghai 等能拼成完整拼音的输入不提升英文", placeholder: "", default: "true", min: 0, max: 0 },
      { key: "always_chinese", kind: "words", title: "始终中文", detail: "这些输入不提升英文，以空格分隔", placeholder: "apple hello", default: "", min: 0, max: 0 },
      { key: "always_english", kind: "words", title: "指定英文", detail: "不受长度和拼音保护限制，以空格分隔。与“始终中文”重复时，以“始终中文”为准", placeholder: "api=API women", default: "", min: 0, max: 0 },
    ],
  }],
  accent: ["#0067c0", "#4cc2ff"], page: query.get("page") ?? "",
}
if (query.has("locked")) for (const key of ["scheme", "renderer", "theme", "font_size"]) delete state.values[key]

let logs = [
  { time: new Date().toISOString(), source: "settings", problem: false, text: "部署完成（毫秒 3120）" },
  { time: new Date(Date.now() - 5000).toISOString(), source: "settings", problem: true, text: "部署失败：没有在规定时间内完成部署" },
  { time: new Date(Date.now() - 9000).toISOString(), source: "settings", problem: false, text: "已修改选项（项目 [emoji]）" },
]

const emit = (status: Status) => window.dispatchEvent(new CustomEvent("demo:status", { detail: status }))
let timer = 0

async function deploy() {
  emit({ step: "正在重新部署", text: "", isFailure: false })
  await new Promise((resolve) => setTimeout(resolve, 2000))
  emit(query.has("fail") ? { step: "", text: "部署失败，没有在规定时间内完成部署", isFailure: true } : { step: "", text: "已生效", isFailure: false })
}

export const demo: Api = {
  Load: async () => structuredClone(state),
  Change: async (changes) => {
    Object.assign(state.values, changes)
    clearTimeout(timer)
    timer = window.setTimeout(deploy, 800)
    return structuredClone(state)
  },
  Deploy: deploy,
  OpenUserDirectory: async () => {},
  OpenNotices: async () => {},
  Logs: async () => logs,
  ClearLogs: async () => { logs = [] },
  ExportLogs: async () => {},
}
