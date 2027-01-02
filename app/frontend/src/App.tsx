import { Fragment, useCallback, useEffect, useRef, useState } from "react"
import { IconAlertTriangle, IconArrowLeft, IconBrush, IconCircleCheck, IconCloudUpload, IconDownload, IconFileText, IconInfoCircle, IconKeyboard, IconList, IconPuzzle, type Icon } from "@tabler/icons-react"
import logo from "@/assets/logo.svg"
import { SyncHint } from "@/components/form"
import { dragRegion, noDrag, TitleBar } from "@/components/titlebar"
import { Button } from "@/components/ui/button"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Spinner } from "@/components/ui/spinner"
import { SidebarWaves } from "@/components/waves"
import { api, onEvent } from "@/lib/api"
import { StoreContext, useAppStore, useStore, type Store } from "@/lib/store"
import { cn } from "@/lib/utils"
import { AboutPage } from "@/pages/about"
import { AppearancePage } from "@/pages/appearance"
import { CandidatesPage } from "@/pages/candidates"
import { InputPage } from "@/pages/input"
import { LogPage } from "@/pages/log"
import { PluginPage, PluginsPage } from "@/pages/plugins"
import { SyncPage } from "@/pages/sync"
import { UpdatePage } from "@/pages/update"

type Page = { id: string; title: string; icon: Icon; content: (props: { open(page: string, plugin?: string): void }) => React.ReactNode }

/** 顺序和名称与 rhyme-mac 的设置界面一致。前四页是选项，后四页是管理，中间有分隔线。 */
const pages: Page[] = [
  { id: "input", title: "输入", icon: IconKeyboard, content: InputPage },
  { id: "candidates", title: "候选", icon: IconList, content: CandidatesPage },
  { id: "plugins", title: "插件", icon: IconPuzzle, content: PluginsPage },
  { id: "appearance", title: "外观", icon: IconBrush, content: AppearancePage },
  { id: "sync", title: "同步", icon: IconCloudUpload, content: SyncPage },
  { id: "update", title: "更新", icon: IconDownload, content: UpdatePage },
  { id: "log", title: "日志", icon: IconFileText, content: LogPage },
  { id: "about", title: "关于", icon: IconInfoCircle, content: AboutPage },
]

export function App() {
  const store = useAppStore()
  const [selected, setSelected] = useState<string>()
  // 正在编辑的插件，没有时显示插件列表。
  const [pluginID, setPluginID] = useState<string>()
  const open = useCallback((page: string, plugin?: string) => { setSelected(page); setPluginID(plugin) }, [])
  useEffect(() => onEvent<string>("page", open), [open])
  const page = pages.find((page) => page.id === (selected ?? store?.page)) ?? pages[0]
  useSyncOnLeave(page.id, store)
  // 读取选项时也要能移动和关闭窗口。
  if (!store) return <TitleBar />
  const plugin = page.id === "plugins" ? store.plugins.find(({ id }) => id === pluginID) : undefined

  return (
    <StoreContext value={store}>
      <TitleBar />
      <div className="flex h-screen">
        <Sidebar current={page.id} open={open} />
        <main className="relative flex min-w-0 flex-1 flex-col">
          <header {...dragRegion} className="flex h-25 shrink-0 items-center justify-between gap-4 px-[clamp(18px,3.5vw,42px)] pt-8 [@media(max-height:600px)]:h-21.5">
            <div className="flex min-w-0 items-center gap-2">
              {plugin && <Button autoFocus variant="ghost" size="icon" aria-label="返回插件列表" className="-ml-2" style={noDrag} onDoubleClick={(event) => event.stopPropagation()} onClick={() => open("plugins")}><IconArrowLeft className="size-5" /></Button>}
              <h1 className="truncate text-2xl font-semibold tracking-[1px]">{plugin?.name ?? page.title}</h1>
            </div>
            {(page.id === "input" || page.id === "candidates") && <SyncHint />}
          </header>
          <Alerts />
          <ScrollArea key={plugin?.id ?? page.id} className="min-h-0 flex-1">
            <div className="flex flex-col gap-5.5 px-[clamp(18px,3.5vw,42px)] pb-16">{plugin ? <PluginPage plugin={plugin} /> : <page.content open={open} />}</div>
          </ScrollArea>
          <Toast />
        </main>
      </div>
    </StoreContext>
  )
}

function Sidebar({ current, open }: { current: string; open(page: string): void }) {
  return (
    <aside className="relative flex w-38.75 shrink-0 flex-col overflow-hidden border-r bg-sidebar min-[841px]:w-47.5">
      <SidebarWaves />
      <div {...dragRegion} className="relative flex h-25 shrink-0 items-center gap-2.5 px-5 pt-3 [@media(max-height:600px)]:h-21.5">
        <img src={logo} alt="" className="size-9.25" />
        <div className="text-[15px] leading-5 font-semibold">韵输入法<small className="block text-[10px] leading-4 font-medium tracking-[2px] text-muted-foreground">RHYME</small></div>
      </div>
      <ScrollArea className="min-h-0 flex-1">
        <nav className="flex flex-col gap-0.75 px-3.25 pb-2">
          {pages.map(({ id, title, icon: Icon }) => (
            <Fragment key={id}>
              {id === "sync" && <hr className="mx-3 my-3 [@media(max-height:600px)]:my-1.5" />}
              <button
                type="button" aria-current={id === current ? "page" : undefined} onClick={() => open(id)}
                className="flex h-10.5 shrink-0 items-center gap-3.25 rounded-[9px] px-3.75 text-left text-muted-foreground outline-none transition-colors hover:bg-accent/60 focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-inset aria-[current=page]:bg-accent aria-[current=page]:font-semibold aria-[current=page]:text-primary [@media(max-height:600px)]:h-9"
              >
                <Icon aria-hidden size={18} stroke={1.8} className="shrink-0" />
                {title}
              </button>
            </Fragment>
          ))}
        </nav>
      </ScrollArea>
      <State />
    </aside>
  )
}

/** 侧栏底部的状态，只反映设置程序知道的情况：能否读取配置、有没有正在进行的操作、上次操作是否失败。 */
function State() {
  const { status, problem } = useStore()
  const isFailure = problem !== "" || status.isFailure
  const text = status.step ? "正在处理" : problem ? "配置无法读取" : status.isFailure ? "操作失败" : "配置正常"
  return (
    <div className="relative flex shrink-0 items-center gap-2.5 px-6 py-4.5 text-xs text-muted-foreground [@media(max-height:600px)]:py-3">
      <span className={cn("size-1.75 rounded-full", status.step ? "bg-primary" : isFailure ? "bg-destructive" : "bg-success")} />
      {text}
    </div>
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

/** 需要处理的错误，显示在标题下方。 */
function Alerts() {
  const { problem, status, clearStatus } = useStore()
  if (!problem && !status.isFailure) return null
  return (
    <div className="flex shrink-0 flex-col gap-2 px-[clamp(18px,3.5vw,42px)] pb-4">
      {problem && (
        <Alert>
          <p className="font-semibold">无法读取选项，修正配置文件后才能在这里修改</p>
          <p className="text-xs leading-[1.6]">{problem}</p>
        </Alert>
      )}
      {status.isFailure && <Alert action={<Button variant="outline" size="sm" className="text-foreground" onClick={clearStatus}>关闭</Button>}>{status.text}</Alert>}
    </div>
  )
}

function Alert({ action, children }: { action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <div role="alert" className="flex items-center gap-2.5 rounded-[9px] bg-accent px-3.5 py-2.5 text-[13px] leading-5 text-destructive">
      <IconAlertTriangle aria-hidden size={18} stroke={1.8} className="shrink-0" />
      <div className="min-w-0 flex-1 break-words select-text">{children}</div>
      {action}
    </div>
  )
}

/** 正在进行的操作和成功的结果，浮在内容上方，不改变布局。 */
function Toast() {
  const { status } = useStore()
  const text = status.step || (status.isFailure ? "" : status.text)
  return (
    <div role="status" className="pointer-events-none absolute inset-x-4 bottom-4 flex justify-center">
      {text && (
        <div className="flex max-w-full items-center gap-2 rounded-[10px] bg-toast px-4.5 py-2.5 text-[13px] leading-5 text-white shadow-lg">
          {status.step ? <Spinner /> : <IconCircleCheck aria-hidden size={17} stroke={1.8} className="shrink-0" />}
          <span className="min-w-0 break-words">{text}{status.step && status.progress ? <span className="tabular-nums">（{Math.round(status.progress * 100)}%）</span> : null}</span>
        </div>
      )}
    </div>
  )
}
