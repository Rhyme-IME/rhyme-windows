import { useId } from "react"
import { Choice, Row, Section, SyncFootnote, SyncMark, Toggle } from "@/components/form"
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
      <Section footer="修改后需要几秒重新部署，期间只能输入英文。">
        <Choice name="scheme" title="拼音方案" items={schemes.map((name) => [name, name])} />
        <Row title="模糊音" detail={values["fuzzy/nl"] === undefined ? "由用户目录里手写的配置文件决定" : undefined} className="items-start py-3">
          <div className="grid grid-cols-[repeat(4,92px)] gap-y-2">
            {fuzzy.map(([name, title]) => <Fuzzy key={name} name={`fuzzy/${name}`} title={title} />)}
          </div>
        </Row>
      </Section>
      <Section title="拼写">
        <Toggle name="correction" title="按键纠错" detail="识别相邻按键的误触" />
        <Toggle name="completion" title="长词补全" detail="没有输完时也显示较长的词" />
        <Toggle name="slash_commit" title="“/”直接上屏" detail="关闭时，“/”用来输入符号和命令" />
      </Section>
      <Section title="中英混合">
        <Toggle name="mixedcode" title="混合编码词库" detail="例如“T恤”“卡拉OK”" />
        <Toggle name="mixedcode_completion" title="混合编码自动补全" disabled={values.mixedcode === "false"} />
      </Section>
      <Section title="英文">
        <Toggle name="english" title="英文候选" detail={replacing && `已由插件“${replacing.name}”代替`} disabled={replacing !== undefined} />
        <Toggle name="english_chinese" title="显示中文翻译" disabled={values.english === "false"} />
        <Choice name="english_spacing" title="自动加空格" items={[["off", "不加空格"], ["smart", "连续输入英文时"], ["before", "单词前"], ["after", "单词后"]]} />
      </Section>
      <Section title="中英文切换" footer={<SyncFootnote />}>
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
    <div className="flex items-center gap-2">
      <Checkbox id={id} checked={values[name] === "true"} disabled={values[name] === undefined} onCheckedChange={(isOn) => change({ [name]: String(isOn === true) })} />
      <label htmlFor={id}>{title}<SyncMark name={name} /></label>
    </div>
  )
}
