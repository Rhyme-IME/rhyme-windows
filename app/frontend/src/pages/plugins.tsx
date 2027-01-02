import { IconAdjustmentsHorizontal, IconChevronRight, IconLetterCase, IconList, IconPuzzle } from "@tabler/icons-react"
import { Card, Note, Section, Stepper, TextOption, Toggle } from "@/components/form"
import { Empty, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty"
import type { Plugin, PluginOption } from "@/lib/api"
import { useStore } from "@/lib/store"

const replacesEnglish = (plugin: Plugin) => plugin.replaces.includes("english")
const optionName = (plugin: Plugin, key: string) => `plugin/${plugin.id}/${key}`

/** 内置插件的列表，点击后在二级页面中修改选项。 */
export function PluginsPage({ open }: { open(page: string, plugin: string): void }) {
  const { plugins, values } = useStore()
  if (plugins.length === 0) {
    return (
      <Empty className="py-16">
        <EmptyHeader>
          <EmptyMedia variant="icon"><IconPuzzle /></EmptyMedia>
          <EmptyTitle>没有内置插件</EmptyTitle>
        </EmptyHeader>
      </Empty>
    )
  }
  return (
    <Card>
      {plugins.map((plugin) => {
        const Icon = replacesEnglish(plugin) ? IconLetterCase : IconPuzzle
        const enabled = values[optionName(plugin, "enabled")]
        return (
          <button
            key={plugin.id} type="button" onClick={() => open("plugins", plugin.id)}
            className="group flex min-h-16 w-full items-center gap-3.5 rounded-md py-3 text-left outline-none focus-visible:ring-2 focus-visible:ring-ring"
          >
            <Icon aria-hidden size={22} stroke={1.7} className="shrink-0 text-primary" />
            <span className="min-w-0 flex-1">
              <span className="block transition-colors group-hover:text-primary">{plugin.name}</span>
              <span className="mt-0.5 block text-xs leading-[1.6] text-muted-foreground">版本 {plugin.version}</span>
            </span>
            <span className="text-[13px] text-muted-foreground">{enabled === undefined ? "自定义" : enabled === "true" ? "已启用" : "未启用"}</span>
            <IconChevronRight aria-hidden size={17} stroke={1.8} className="shrink-0 text-muted-foreground" />
          </button>
        )
      })}
    </Card>
  )
}

/** 一个插件的开关和选项，内容由它的清单决定。 */
export function PluginPage({ plugin }: { plugin: Plugin }) {
  const { values } = useStore()
  const enabled = values[optionName(plugin, "enabled")]
  const option = ({ key, kind, title, detail, placeholder, min, max }: PluginOption) => {
    const common = { name: optionName(plugin, key), title, detail, disabled: enabled !== "true" }
    if (kind === "flag") return <Toggle key={key} {...common} />
    if (kind === "number") return <Stepper key={key} {...common} min={min} max={max} />
    return <TextOption key={key} {...common} placeholder={placeholder} />
  }
  const rules = plugin.options.filter(({ kind }) => kind !== "words")
  const words = plugin.options.filter(({ kind }) => kind === "words")
  return (
    <>
      <div>
        <Card><Toggle name={optionName(plugin, "enabled")} title="启用插件" detail={`版本 ${plugin.version}`} /></Card>
        <Note>{plugin.summary}{replacesEnglish(plugin) && "启用后代替“输入”里的英文候选。"}插件选项只保存在本机。</Note>
      </div>
      {rules.length > 0 && <Section title="识别规则" icon={IconAdjustmentsHorizontal}>{rules.map(option)}</Section>}
      {words.length > 0 && <Section title="例外词表" icon={IconList}>{words.map(option)}</Section>}
    </>
  )
}
