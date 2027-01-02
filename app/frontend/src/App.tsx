import { useEffect, useRef, useState, type CSSProperties } from "react"
import { IconAlertTriangle, IconBrush, IconCircleArrowDown, IconCircleCheck, IconFileText, IconKeyboard, IconListNumbers, IconPuzzle, IconRefresh, type Icon } from "@tabler/icons-react"
import { Button } from "@/components/ui/button"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Spinner } from "@/components/ui/spinner"
import { api, onEvent } from "@/lib/api"
import { StoreContext, useAppStore, useStore, type Store } from "@/lib/store"
import { cn } from "@/lib/utils"
import { AppearancePage } from "@/pages/appearance"
import { CandidatesPage } from "@/pages/candidates"
import { InputPage } from "@/pages/input"
import { LogPage } from "@/pages/log"
import { PluginsPage } from "@/pages/plugins"
import { SyncPage } from "@/pages/sync"
import { UpdatePage } from "@/pages/update"

/** 顺序、名称和颜色与 rime-mac 的 SettingsView.Page 一致。 */
const pages: { id: string; title: string; icon: Icon; color: string; content: () => React.ReactNode }[] = [
  { id: "input", title: "输入", icon: IconKeyboard, color: "#8e8e93", content: InputPage },
  { id: "candidates", title: "候选", icon: IconListNumbers, color: "#f08300", content: CandidatesPage },
  { id: "plugins", title: "插件", icon: IconPuzzle, color: "#e0457b", content: PluginsPage },
  { id: "appearance", title: "外观", icon: IconBrush, color: "#a550d4", content: AppearancePage },
  { id: "sync", title: "同步", icon: IconRefresh, color: "#2fa84f", content: SyncPage },
  { id: "update", title: "更新", icon: IconCircleArrowDown, color: "#2a9db0", content: UpdatePage },
  { id: "log", title: "日志", icon: IconFileText, color: "#a2845e", content: LogPage },
]

export function App() {
  const store = useAppStore()
  const [selected, setSelected] = useState<string>()
  useEffect(() => onEvent<string>("page", setSelected), [])
  const page = pages.find((page) => page.id === (selected ?? store?.page)) ?? pages[0]
  useSyncOnLeave(page.id, store)
  if (!store) return null
  const style = { "--accent-light": store.accent[0], "--accent-dark": store.accent[1] } as CSSProperties

  return (
    <StoreContext value={store}>
      <AccentColor style={style} />
      <div className="flex h-screen">
        <nav className="flex w-45 shrink-0 flex-col gap-1 p-2">
          {pages.map(({ id, title, icon: Icon, color }) => (
            <button
              key={id} type="button" aria-current={id === page.id ? "page" : undefined} onClick={() => setSelected(id)}
              className="relative flex h-9 items-center gap-3 rounded-md px-3 text-left outline-none transition-colors hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring aria-[current=page]:bg-accent"
            >
              {id === page.id && <span className="absolute left-0 h-4 w-[3px] rounded-full bg-primary" />}
              <span className="flex size-5 items-center justify-center rounded-[5px] text-white" style={{ background: color }}><Icon size={14} stroke={2} /></span>
              {title}
            </button>
          ))}
        </nav>
        <main className="flex min-w-0 flex-1 flex-col overflow-hidden rounded-tl-lg border-t border-l bg-layer">
          <h1 className="px-6 pt-4 pb-3 text-xl leading-7 font-semibold">{page.title}</h1>
          {store.problem && <Problem text={store.problem} />}
          {page.id === "log" ? <LogPage /> : (
            <ScrollArea key={page.id} className="min-h-0 flex-1">
              <div className="flex flex-col gap-6 px-6 pt-1 pb-6"><page.content /></div>
            </ScrollArea>
          )}
          <StatusBar />
        </main>
      </div>
    </StoreContext>
  )
}

/** 离开选项页面后，把修改过的万象设置同步到其他设备。没有改动时不联网。 */
function useSyncOnLeave(page: string, store: Store | undefined) {
  const previous = useRef(page)
  const isEnabled = store !== undefined && store.sync.server !== "" && store.sync.syncsSettings
  const update = store?.update
  useEffect(() => {
    const left = previous.current
    previous.current = page
    if (left !== page && isEnabled && (left === "input" || left === "candidates")) void update?.(() => api.SyncChanged())
  }, [page, isEnabled, update])
}

/** 弹出的菜单不在主界面里，所以强调色写在根元素上。 */
function AccentColor({ style }: { style: CSSProperties }) {
  useEffect(() => {
    for (const [name, value] of Object.entries(style)) document.documentElement.style.setProperty(name, value)
  }, [style])
  return null
}

function Problem({ text }: { text: string }) {
  return (
    <div role="alert" className="mx-6 mb-4 flex gap-2 rounded-lg border bg-card px-4 py-3">
      <IconAlertTriangle className="size-5 shrink-0 text-destructive" />
      <div className="min-w-0">
        <p>无法读取选项，修正配置文件后才能在这里修改</p>
        <p className="text-xs leading-4 break-words text-muted-foreground select-text">{text}</p>
      </div>
    </div>
  )
}

/** 正在进行的操作和结果，没有内容时不占位置。 */
function StatusBar() {
  const { status, clearStatus } = useStore()
  if (!status.step && !status.text) return null
  return (
    <div role="status" className="flex items-center gap-2 border-t px-6 py-2.5 text-[13px]">
      {status.step ? (
        <>
          <Spinner />
          <span className="flex-1">{status.step}{status.progress ? <span className="tabular-nums">（{Math.round(status.progress * 100)}%）</span> : null}</span>
        </>
      ) : (
        <>
          {status.isFailure ? <IconAlertTriangle className="size-4 shrink-0 text-destructive" /> : <IconCircleCheck className="size-4 shrink-0 text-success" />}
          <span className={cn("min-w-0 flex-1 break-words", status.isFailure && "select-text")}>{status.text}</span>
          {status.isFailure && <Button variant="outline" size="sm" onClick={clearStatus}>关闭</Button>}
        </>
      )}
    </div>
  )
}
