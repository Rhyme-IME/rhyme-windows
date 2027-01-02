/** 与后台的接口，名称和字段与 app_windows.go 一致。 */
export type Values = Record<string, string>

export type PluginOption = {
  key: string
  kind: "flag" | "number" | "words"
  title: string
  detail: string
  placeholder: string
  default: string
  min: number
  max: number
}

/** 随程序内置的插件，选项的名称为 plugin/<插件>/<选项>。 */
export type Plugin = { id: string; name: string; version: string; summary: string; replaces: string[]; options: PluginOption[] }

export type Package = { version: string; size: number }

export type Connection = { server: string; username: string; password: string; directory: string }

export type Sync = Omit<Connection, "password"> & {
  autoSync: boolean
  syncsSettings: boolean
  syncsClipboard: boolean
  /** 本机不同步的选项。 */
  excludedSettings: string[]
  clipboardProblem: string
  /** 在其他设备上显示的名称，没有设置时为空。 */
  name: string
  device: string
  last: { time: string; text: string; isFailure: boolean } | null
}

/** 与 preferences_windows.go 的字段一致。 */
export type Preference = "autoSync" | "syncsSettings" | "syncsClipboard" | "autoUpdate"

/** 与 background_windows.go 的 tasks 一致。 */
export type Task = "sync" | "import" | "check" | "wanxiang" | "revert" | "model" | "remove-model" | "app"

export type State = {
  /** 缺少的选项由手写的配置文件决定，不能在界面上修改。 */
  values: Values
  problem: string
  version: string
  wanxiang: string
  hasModel: boolean
  plugins: Plugin[]
  sync: Sync
  /** 与其他设备一致的选项。 */
  synced: string[]
  autoUpdate: boolean
  updates: { time: string; app: Package | null; wanxiang: Package | null; model: Package | null }
  /** 可以退回的万象版本，没有时为空。 */
  previous: string
  accent: string[]
  page: string
}

/** progress 在 0 到 1 之间，无法得知时为 0。 */
export type Status = { step: string; progress?: number; text: string; isFailure: boolean }

export type LogEntry = { time: string; source: string; problem: boolean; text: string }

export type Api = {
  Load(): Promise<State>
  Change(changes: Values): Promise<State>
  Deploy(): Promise<void>
  Connect(form: Connection): Promise<State>
  Disconnect(): Promise<State>
  Rename(name: string): Promise<State>
  SetPreference(name: Preference, isOn: boolean): Promise<State>
  SetSyncItems(keys: string[], isOn: boolean): Promise<State>
  Run(task: Task): Promise<State>
  SyncChanged(): Promise<State>
  OpenUserDirectory(): Promise<void>
  OpenNotices(): Promise<void>
  Logs(): Promise<LogEntry[]>
  ClearLogs(): Promise<void>
  ExportLogs(onlyProblems: boolean): Promise<void>
}

declare global {
  interface Window {
    go?: { main: { App: Api } }
    runtime?: {
      EventsOn(name: string, callback: (data: never) => void): () => void
      BrowserOpenURL(url: string): void
      WindowMinimise(): void
      WindowToggleMaximise(): void
      WindowIsMaximised(): Promise<boolean>
      Quit(): void
    }
    wails?: { flags: { enableResize: boolean; resizeEdge?: string } }
  }
}

/** 在浏览器中打开时使用演示数据，只用于开发。 */
export const api: Api = window.go?.main.App ?? (await import("./demo")).demo

export function onEvent<T>(name: string, callback: (data: T) => void): () => void {
  return window.runtime?.EventsOn(name, callback as (data: never) => void) ?? demoListen(name, callback as (data: unknown) => void)
}

function demoListen(name: string, callback: (data: unknown) => void) {
  const listener = (event: Event) => callback((event as CustomEvent).detail)
  window.addEventListener(`demo:${name}`, listener)
  return () => window.removeEventListener(`demo:${name}`, listener)
}

/** 在系统的浏览器中打开链接。设置窗口只显示自己的页面，不能直接跳转。 */
export function openLink(url: string) {
  if (window.runtime) window.runtime.BrowserOpenURL(url)
  else window.open(url, "_blank", "noreferrer")
}

/** 后台返回的错误是文字。 */
export function errorText(error: unknown): string {
  return error instanceof Error ? error.message : String(error)
}
