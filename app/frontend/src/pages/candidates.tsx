import { IconAdjustmentsHorizontal, IconList, IconWorld } from "@tabler/icons-react"
import { Choice, Section, Stepper, SyncFootnote, Toggle } from "@/components/form"
import { useStore } from "@/lib/store"

export function CandidatesPage() {
  const { values, hasModel } = useStore()
  const isLearning = values.personal_dictionary !== "false"
  const usesContext = isLearning && values.user_predict !== "off"
  return (
    <>
      <Section title="候选数量" icon={IconList} footer="数字键 7、8、9、0 用来输入声调。超过 6 个时，第 7 个起的候选用方向键或鼠标选择。">
        <Stepper name="page_size" title="每页候选数" min={1} max={10} />
      </Section>
      <Section title="显示" icon={IconWorld}>
        <Choice name="script" title="文字" items={[["s2s", "简体"], ["s2t", "繁体"], ["s2hk", "香港繁体"], ["s2tw", "台湾繁体"]]} />
        <Toggle name="emoji" title="表情候选" />
        <Toggle name="tone_display" title="拼音显示声调" />
        <Toggle name="charset_filter" title="隐藏生僻字" />
      </Section>
      <Section title="排序和联想" icon={IconAdjustmentsHorizontal} footer={<SyncFootnote />}>
        <Toggle name="personal_dictionary" title="记住选词习惯" detail="关闭后不再学习，也不使用个人词库" />
        <Choice name="user_predict" title="上下文" disabled={!isLearning} items={[["off", "关闭"], ["reorder", "根据上文调整候选顺序"], ["post", "上屏后显示联想词"]]} />
        <Stepper name="max_context_length" title="参考的上文长度" unit=" 字" min={1} max={30} disabled={!isLearning || values.user_predict === "off"} />
        <Toggle
          name="number_classifiers" title="数字后量词优先" disabled={!usesContext}
          detail={usesContext ? "例如“3”之后输入 jian，首选为“件”" : "需要打开“记住选词习惯”和“上下文”"}
        />
        <Toggle name="contextual_suggestions" title="使用语法模型排序" detail={hasModel ? undefined : "需要先在“更新”里下载语法模型"} />
        <Toggle name="fallback_reorder" title="退格重打时交换候选" detail="上屏后退格再输入相同拼音，第二候选排到最前" />
      </Section>
    </>
  )
}
