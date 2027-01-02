import { useState } from "react"
import { IconBrush, IconDeviceDesktop, IconKeyboard } from "@tabler/icons-react"
import { Choice, Heading, lockedText, Note, Row, Section, Toggle } from "@/components/form"
import { Preview } from "@/components/preview"
import { Button } from "@/components/ui/button"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Slider } from "@/components/ui/slider"
import { useStore } from "@/lib/store"

const defaults = { renderer: "native", theme: "system", layout: "horizontal", font_size: "14", hint: "true", hint_size: "20" }
/** 与 options.go 的 fontSizes 一致。 */
const fontSizes: Record<string, [number, number]> = { native: [12, 28], classic: [9, 21] }

export function AppearancePage() {
  const { values, change } = useStore()
  // 拖动时只更新预览，松开后才保存。
  const [draft, setDraft] = useState<number>()
  const fontSize = draft ?? Number(values.font_size ?? 14)
  const isClassic = values.renderer === "classic"
  const [min, max] = fontSizes[values.renderer] ?? [fontSize, fontSize]
  const keys = Object.keys(defaults) as (keyof typeof defaults)[]
  const isDefault = keys.every((key) => values[key] === defaults[key])
  const canReset = keys.every((key) => values[key] !== undefined)

  return (
    <>
      <section>
        <Heading title="候选窗预览" icon={IconDeviceDesktop}>
          <Button variant="outline" disabled={isDefault || !canReset} onClick={() => change(defaults)}>恢复默认</Button>
        </Heading>
        <div className="flex min-h-37 items-center justify-center rounded-card bg-dots">
          <ScrollArea horizontal className="max-w-full">
            <div className="p-5"><Preview renderer={values.renderer} theme={values.theme} layout={values.layout} fontSize={fontSize} /></div>
          </ScrollArea>
        </div>
        <Note>{values.renderer === undefined && "使用自定义的配色，预览只供参考。"}恢复默认后使用微软拼音的样式。</Note>
      </section>
      <Section title="候选窗" icon={IconBrush} footer="修改后立即用于所有程序。">
        <Choice name="theme" title="颜色" items={[["system", "跟随系统"], ["light", "浅色"], ["dark", "深色"]]} />
        <Choice name="layout" title="排列" items={[["horizontal", "横排"], ["vertical", "竖排"]]} />
        <Row title="字号" detail={values.font_size === undefined ? lockedText : undefined}>
          <Slider
            aria-label="字号" className="w-42" min={min} max={max} step={1} value={[fontSize]} disabled={values.font_size === undefined}
            onValueChange={([size]) => setDraft(size)}
            onValueCommit={([size]) => { setDraft(undefined); change({ font_size: String(size) }) }}
          />
          <span className="w-6 text-right tabular-nums">{fontSize}</span>
        </Row>
        <Choice name="renderer" title="绘制方式" detail="小狼毫的绘制方式没有翻页箭头" items={[["native", "微软拼音"], ["classic", "小狼毫"]]} />
      </Section>
      <Section title="切换提示" icon={IconKeyboard}>
        <Toggle name="hint" title="显示切换提示" detail="切换中英文、简繁等状态时，在光标旁显示" />
        <Choice name="hint_size" title="中英图标大小" disabled={values.hint === "false" || isClassic} items={[["16", "小"], ["20", "中"], ["32", "大"]]} />
      </Section>
    </>
  )
}
