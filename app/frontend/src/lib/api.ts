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

export type State = {
  /** 缺少的选项由手写的配置文件决定，不能在界面上修改。 */
  values: Values
  problem: string
  version: string
  wanxiang: string
  hasModel: boolean
  plugins: Plugin[]
  accent: string[]
  page: string
}

export type Status = { step: string; text: string; isFailure: boolean }

export type LogEntry = { time: string; source: string; problem: boolean; text: string }

export type Api = {
  Load(): Promise<State>
  Change(changes: Values): Promise<State>
  Deploy(): Promise<void>
  OpenUserDirectory(): Promise<void>
  OpenNotices(): Promise<void>
  Logs(): Promise<LogEntry[]>
  ClearLogs(): Promise<void>
  ExportLogs(onlyProblems: boolean): Promise<void>
}

declare global {
  interface Window {
    go?: { main: { App: Api } }
    runtime?: { EventsOn(name: string, callback: (data: never) => void): () => void }
  }
}

export const isNative = window.go !== undefined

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

/** 后台返回的错误是文字。 */
export function errorText(error: unknown): string {
  return error instanceof Error ? error.message : String(error)
}
