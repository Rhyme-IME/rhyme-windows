import { useId } from "react"
import { IconBrush, IconKeyboard, IconLanguage, IconSwitchHorizontal, IconWorld } from "@tabler/icons-react"
import { Choice, lockedText, Section, SyncFootnote, SyncMark, Toggle } from "@/components/form"
import { Checkbox } from "@/components/ui/checkbox"
import { useStore } from "@/lib/store"

/** 与 options.go 的 Schemes 一致。 */
const schemes = ["全拼", "自然码", "小鹤双拼", "微软双拼", "搜狗双拼", "智能ABC", "紫光双拼", "拼音加加", "国标双拼"]

const fuzzy = [
  ["z_zh", "z / zh"], ["c_ch", "c / ch"], ["s_sh", "s / sh"], ["nl", "n / l"], ["hf", "h / f"],
  ["rl", "r / l"], ["ry", "r / y"], ["kg", "k / g"], ["en_eng", "en / eng"], ["in_ing", "in / ing"],
]

export function InputPage() {
  const { values, plugins } = useStore()
  const replacing = plugins.find(({ id, replaces }) => replaces.includes("english") && values[`plugin/${id}/enabled`] === "true")
  return (
    <>
      <Section title="拼音设置" icon={IconKeyboard} footer="修改后需要几秒重新部署，期间只能输入英文。">
        <Choice name="scheme" title="拼音方案" items={schemes.map((name) => [name, name])} />
        <div role="group" aria-label="模糊音" className="@container pt-3.5 pb-4.25">
          <p>模糊音<span className="ml-3.5 text-xs text-muted-foreground">{values["fuzzy/nl"] === undefined ? lockedText : `已开启 ${fuzzy.filter(([name]) => values[`fuzzy/${name}`] === "true").length} 项`}</span></p>
          <div className="mt-3.5 grid grid-cols-3 gap-2.25 @min-[590px]:grid-cols-5">
            {fuzzy.map(([name, title]) => <Fuzzy key={name} name={`fuzzy/${name}`} title={title} />)}
          </div>
        </div>
      </Section>
      <Section title="拼写" icon={IconBrush}>
        <Toggle name="correction" title="按键纠错" detail="识别相邻按键的误触" />
        <Toggle name="completion" title="长词补全" detail="没有输完时也显示较长的词" />
        <Toggle name="slash_commit" title="“/”直接上屏" detail="关闭时，“/”用来输入符号和命令" />
      </Section>
      <Section title="中英混合" icon={IconWorld}>
        <Toggle name="mixedcode" title="混合编码词库" detail="例如“T恤”“卡拉OK”" />
        <Toggle name="mixedcode_completion" title="混合编码自动补全" disabled={values.mixedcode === "false"} />
      </Section>
      <Section title="英文" icon={IconLanguage}>
        <Toggle name="english" title="英文候选" detail={replacing && `已由插件“${replacing.name}”代替`} disabled={replacing !== undefined} />
        <Toggle name="english_chinese" title="显示中文翻译" disabled={values.english === "false"} />
        <Choice name="english_spacing" title="自动加空格" items={[["off", "不加空格"], ["smart", "连续输入英文时"], ["before", "单词前"], ["after", "单词后"]]} />
      </Section>
      <Section title="中英文切换" icon={IconSwitchHorizontal} footer={<SyncFootnote />}>
        <Choice name="switch_key" title="切换按键" items={[["both", "左右 Shift"], ["left", "左 Shift"], ["right", "右 Shift"], ["none", "不使用 Shift"]]} />
        <Toggle name="remembers_mode" title="按程序记住中英文" detail="关闭后，所有程序共用一个状态" />
      </Section>
    </>
  )
}

function Fuzzy({ name, title }: { name: string; title: string }) {
  const { values, change } = useStore()
  const id = useId()
  return (
    <label htmlFor={id} className="flex h-9.5 items-center justify-center gap-1.5 rounded-lg border text-[13px] whitespace-nowrap transition-colors hover:bg-accent/60 has-disabled:opacity-50 has-data-checked:border-transparent has-data-checked:bg-accent has-data-checked:text-primary">
      <Checkbox id={id} checked={values[name] === "true"} disabled={values[name] === undefined} onCheckedChange={(isOn) => change({ [name]: String(isOn === true) })} />
      <span>{title}<SyncMark name={name} /></span>
    </label>
  )
}
