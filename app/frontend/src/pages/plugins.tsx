import { Section, Stepper, TextOption, Toggle } from "@/components/form"
import { useStore } from "@/lib/store"

/** 内置插件的开关和选项，内容由各插件的清单决定。 */
export function PluginsPage() {
  const { plugins, values } = useStore()
  if (plugins.length === 0) return <p className="text-muted-foreground">没有内置插件</p>
  return plugins.map((plugin) => {
    const name = (key: string) => `plugin/${plugin.id}/${key}`
    const disabled = values[name("enabled")] !== "true"
    return (
      <Section key={plugin.id} footer={`${plugin.summary}这些选项只保存在本机。`}>
        <Toggle name={name("enabled")} title={plugin.name} detail={`版本 ${plugin.version}`} />
        {plugin.options.map(({ key, kind, title, detail, placeholder, min, max }) => {
          const common = { name: name(key), title, detail, disabled }
          if (kind === "flag") return <Toggle key={key} {...common} />
          if (kind === "number") return <Stepper key={key} {...common} min={min} max={max} />
          return <TextOption key={key} {...common} placeholder={placeholder} />
        })}
      </Section>
    )
  })
}
