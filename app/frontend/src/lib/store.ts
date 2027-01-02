import { createContext, useCallback, useContext, useEffect, useRef, useState } from "react"
import { api, errorText, onEvent, type State, type Status, type Values } from "./api"

export type Store = State & {
  status: Status
  clearStatus(): void
  change(changes: Values): void
  /** 运行后台操作，失败时显示原因。 */
  run(action: () => Promise<unknown>): void
  /** 运行返回新状态的操作，失败时显示原因并返回 false。 */
  update(action: () => Promise<State>): Promise<boolean>
}

const idle: Status = { step: "", text: "", isFailure: false }

export function useAppStore(): Store | undefined {
  const [state, setState] = useState<State>()
  const [status, setStatus] = useState<Status>(idle)
  const latest = useRef(0)

  const reload = useCallback(async () => {
    const request = ++latest.current
    const loaded = await api.Load()
    if (request === latest.current) setState(loaded)
  }, [])

  useEffect(() => {
    void reload()
    // 切换到其他程序时，配置文件可能被手动修改。
    window.addEventListener("focus", reload)
    return () => window.removeEventListener("focus", reload)
  }, [reload])

  useEffect(() => onEvent<Status>("status", setStatus), [])

  // 成功的提示自动消失，错误保留到手动关闭。
  useEffect(() => {
    if (!status.text || status.isFailure) return
    const timer = setTimeout(() => setStatus(idle), 3000)
    return () => clearTimeout(timer)
  }, [status])

  const fail = useCallback((error: unknown) => setStatus({ step: "", text: errorText(error), isFailure: true }), [])

  const change = useCallback((changes: Values) => {
    // 先显示新的取值，连续修改时只采用最后一次的结果。
    const request = ++latest.current
    setState((current) => current && { ...current, values: { ...current.values, ...changes } })
    api.Change(changes).then(
      (next) => { if (request === latest.current) setState(next) },
      (error) => { fail(error); void reload() },
    )
  }, [fail, reload])

  const update = useCallback(async (action: () => Promise<State>) => {
    try {
      const next = await action()
      latest.current++
      setState(next)
      return true
    } catch (error) {
      fail(error)
      void reload()
      return false
    }
  }, [fail, reload])
  const run = useCallback((action: () => Promise<unknown>) => void action().catch(fail), [fail])
  const clearStatus = useCallback(() => setStatus(idle), [])

  return state && { ...state, status, clearStatus, change, run, update }
}

export const StoreContext = createContext<Store | undefined>(undefined)

export function useStore(): Store {
  const store = useContext(StoreContext)
  if (!store) throw new Error("缺少 StoreContext")
  return store
}
