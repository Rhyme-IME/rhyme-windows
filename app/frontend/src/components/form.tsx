import { useId, useState, type ReactNode } from "react"
import { IconCloudCheck, IconMinus, IconPlus, type Icon } from "@tabler/icons-react"
import { cn } from "@/lib/utils"
import { useStore } from "@/lib/store"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Switch } from "@/components/ui/switch"

export const lockedText = "由用户目录里手写的配置文件决定"

/** 分组的标题，右侧可放状态或按钮。 */
export function Heading({ title, icon: Icon, children }: { title: string; icon: Icon; children?: ReactNode }) {
  return (
    <div className="mb-2.5 flex items-center justify-between gap-3 pl-0.5">
      <h2 className="flex items-center gap-2 font-semibold"><Icon aria-hidden size={17} stroke={1.8} className="shrink-0 text-primary" />{title}</h2>
      {children}
    </div>
  )
}

/** 一组选项，标题在上，说明在下。 */
export function Section({ title, icon, aside, footer, children }: { title: string; icon: Icon; aside?: ReactNode; footer?: ReactNode; children: ReactNode }) {
  return (
    <section>
      <Heading title={title} icon={icon}>{aside}</Heading>
      <Card>{children}</Card>
      {footer && <Note>{footer}</Note>}
    </section>
  )
}

export function Card({ children }: { children: ReactNode }) {
  return <div className="divide-y rounded-card border bg-card px-4.5">{children}</div>
}

export function Note({ children }: { children: ReactNode }) {
  return <p className="mx-1 mt-2.25 text-xs leading-[1.6] text-muted-foreground">{children}</p>
}

/** 已与其他设备同步的标记。 */
export function SyncMark({ name }: { name: string }) {
  const { synced } = useStore()
  if (!synced.includes(name)) return null
  return <IconCloudCheck role="img" aria-label="已同步" stroke={1.8} className="ml-1.5 inline size-4 align-[-3px] text-primary/75" />
}

const useSyncsSettings = () => {
  const { sync } = useStore()
  return sync.server !== "" && sync.syncsSettings
}

/** 标题右侧的简短说明。 */
export function SyncHint() {
  const isSynced = useSyncsSettings()
  return (
    <span className="flex items-center gap-1 text-xs text-muted-foreground">
      {isSynced ? <><IconCloudCheck aria-hidden stroke={1.8} className="size-4 text-primary/75" />标记表示已同步</> : "仅保存在本机"}
    </span>
  )
}

export function SyncFootnote() {
  if (!useSyncsSettings()) return "这些选项只保存在本机。需要与其他设备共用时，在“同步”中打开“同步万象设置”。"
  return (
    <>带有 <IconCloudCheck role="img" aria-label="同步" stroke={1.8} className="inline size-3.5 align-[-2px] text-primary/75" /> 标记的选项已与其他设备同步，在任意一台设备上修改后，其他设备同步时更新。没有标记的选项只保存在本机，或尚未同步。</>
  )
}

/** 一行，左侧是名称和说明，右侧是控件。 */
export function Row({ title, mark, detail, htmlFor, children, className }: { title: string; mark?: ReactNode; detail?: ReactNode; htmlFor?: string; children?: ReactNode; className?: string }) {
  return (
    <div className={cn("flex min-h-13.75 items-center justify-between gap-4.5 py-3", className)}>
      <div className="min-w-0">
        <label htmlFor={htmlFor}>{title}{mark}</label>
        {detail && <p className="mt-0.5 text-xs leading-[1.6] text-muted-foreground">{detail}</p>}
      </div>
      {children && <div className="flex shrink-0 items-center gap-2">{children}</div>}
    </div>
  )
}

type OptionProps = { name: string; title: string; detail?: string; disabled?: boolean }

export function Toggle({ name, title, detail, disabled }: OptionProps) {
  const { values, change } = useStore()
  const id = useId()
  const isLocked = values[name] === undefined
  return (
    <Row title={title} mark={<SyncMark name={name} />} detail={isLocked ? lockedText : detail} htmlFor={id}>
      <Switch id={id} checked={values[name] === "true"} disabled={isLocked || disabled} onCheckedChange={(isOn) => change({ [name]: String(isOn) })} />
    </Row>
  )
}

export function Choice({ name, title, detail, disabled, items }: OptionProps & { items: [value: string, title: string][] }) {
  const { values, change } = useStore()
  const id = useId()
  const isLocked = values[name] === undefined
  return (
    <Row title={title} mark={<SyncMark name={name} />} detail={isLocked ? lockedText : detail} htmlFor={id}>
      <Select value={values[name] ?? ""} disabled={isLocked || disabled} onValueChange={(value) => change({ [name]: value })}>
        <SelectTrigger id={id} className="min-w-31">
          <SelectValue placeholder="自定义" />
        </SelectTrigger>
        <SelectContent position="popper" align="end">
          {items.map(([value, title]) => <SelectItem key={value} value={value}>{title}</SelectItem>)}
        </SelectContent>
      </Select>
    </Row>
  )
}

/** 每次修改都要重新部署，所以按回车或离开输入框后才保存。 */
export function TextOption({ name, title, detail, disabled, placeholder }: OptionProps & { placeholder?: string }) {
  const { values, change } = useStore()
  const id = useId()
  const [draft, setDraft] = useState<string>()
  const saved = values[name]
  const isLocked = saved === undefined
  const save = () => {
    const text = draft?.trim().replace(/\s+/g, " ")
    setDraft(undefined)
    if (text !== undefined && text !== saved) change({ [name]: text })
  }
  return (
    <Row title={title} mark={<SyncMark name={name} />} detail={isLocked ? lockedText : detail} htmlFor={id}>
      <Input
        id={id} className="w-56" spellCheck={false} autoCapitalize="off" autoComplete="off" placeholder={placeholder}
        value={draft ?? saved ?? ""} disabled={isLocked || disabled}
        onChange={(event) => setDraft(event.target.value)} onBlur={save}
        onKeyDown={(event) => { if (event.key === "Enter" && !event.nativeEvent.isComposing) event.currentTarget.blur() }}
      />
    </Row>
  )
}

export function Stepper({ name, title, detail, disabled, min, max, unit = "" }: OptionProps & { min: number; max: number; unit?: string }) {
  const { values, change } = useStore()
  const isLocked = values[name] === undefined
  const value = Number(values[name])
  const step = (offset: number) => change({ [name]: String(value + offset) })
  return (
    <Row title={title} mark={<SyncMark name={name} />} detail={isLocked ? lockedText : detail}>
      <div className="flex items-center rounded-lg border bg-background">
        <Button variant="ghost" size="icon" aria-label={`减少${title}`} disabled={isLocked || disabled || value <= min} onClick={() => step(-1)}><IconMinus className="size-3.5" /></Button>
        <span className={cn("min-w-10 text-center text-[13px] tabular-nums", (isLocked || disabled) && "opacity-50")}>{isLocked ? "自定义" : `${value}${unit}`}</span>
        <Button variant="ghost" size="icon" aria-label={`增加${title}`} disabled={isLocked || disabled || value >= max} onClick={() => step(1)}><IconPlus className="size-3.5" /></Button>
      </div>
    </Row>
  )
}
