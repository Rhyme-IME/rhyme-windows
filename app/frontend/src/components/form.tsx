import { useId, type ReactNode } from "react"
import { IconMinus, IconPlus } from "@tabler/icons-react"
import { cn } from "@/lib/utils"
import { useStore } from "@/lib/store"
import { Button } from "@/components/ui/button"
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select"
import { Switch } from "@/components/ui/switch"

const lockedText = "由用户目录里手写的配置文件决定"

/** 一组选项，标题在上，说明在下。 */
export function Section({ title, footer, children }: { title?: string; footer?: ReactNode; children: ReactNode }) {
  return (
    <section>
      {title && <h2 className="mb-2 font-semibold">{title}</h2>}
      <div className="divide-y rounded-lg border bg-card">{children}</div>
      {footer && <p className="mt-2 px-4 text-xs leading-4 text-muted-foreground">{footer}</p>}
    </section>
  )
}

/** 一行，左侧是名称和说明，右侧是控件。 */
export function Row({ title, detail, htmlFor, children, className }: { title: string; detail?: ReactNode; htmlFor?: string; children?: ReactNode; className?: string }) {
  return (
    <div className={cn("flex min-h-12 items-center justify-between gap-4 px-4 py-2", className)}>
      <div className="min-w-0">
        <label htmlFor={htmlFor}>{title}</label>
        {detail && <p className="text-xs leading-4 text-muted-foreground">{detail}</p>}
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
    <Row title={title} detail={isLocked ? lockedText : detail} htmlFor={id}>
      <Switch id={id} checked={values[name] === "true"} disabled={isLocked || disabled} onCheckedChange={(isOn) => change({ [name]: String(isOn) })} />
    </Row>
  )
}

export function Choice({ name, title, detail, disabled, items }: OptionProps & { items: [value: string, title: string][] }) {
  const { values, change } = useStore()
  const id = useId()
  const isLocked = values[name] === undefined
  return (
    <Row title={title} detail={isLocked ? lockedText : detail} htmlFor={id}>
      <Select value={values[name] ?? ""} disabled={isLocked || disabled} onValueChange={(value) => change({ [name]: value })}>
        <SelectTrigger id={id} className="min-w-32 bg-secondary">
          <SelectValue placeholder="自定义" />
        </SelectTrigger>
        <SelectContent position="popper" align="end">
          {items.map(([value, title]) => <SelectItem key={value} value={value}>{title}</SelectItem>)}
        </SelectContent>
      </Select>
    </Row>
  )
}

export function Stepper({ name, title, detail, disabled, min, max, unit = "" }: OptionProps & { min: number; max: number; unit?: string }) {
  const { values, change } = useStore()
  const isLocked = values[name] === undefined
  const value = Number(values[name])
  const step = (offset: number) => change({ [name]: String(value + offset) })
  return (
    <Row title={title} detail={isLocked ? lockedText : detail}>
      <span className={cn("tabular-nums", (isLocked || disabled) && "opacity-50")}>{isLocked ? "自定义" : `${value}${unit}`}</span>
      <div className="flex gap-1">
        <Button variant="outline" size="icon-sm" aria-label={`减少${title}`} disabled={isLocked || disabled || value <= min} onClick={() => step(-1)}><IconMinus /></Button>
        <Button variant="outline" size="icon-sm" aria-label={`增加${title}`} disabled={isLocked || disabled || value >= max} onClick={() => step(1)}><IconPlus /></Button>
      </div>
    </Row>
  )
}
