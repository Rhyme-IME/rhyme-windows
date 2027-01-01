import { useSyncExternalStore } from "react"
import { cn } from "@/lib/utils"

const query = matchMedia("(prefers-color-scheme: dark)")
const subscribe = (callback: () => void) => {
  query.addEventListener("change", callback)
  return () => query.removeEventListener("change", callback)
}

/** 颜色取自 resources/weasel.yaml，尺寸取自 NativeLayout.cpp，单位是 14 像素字号下的像素。 */
const colors = {
  light: { back: "#f9f9f9", border: "rgb(0 0 0 / 6%)", text: "#1a1a1a", label: "#5f5f5f", selected: "#f0f0f0", mark: "#0067c0", next: "#1a1a1a", previous: "#aaaaaa" },
  dark: { back: "#2c2c2c", border: "rgb(0 0 0 / 20%)", text: "#ffffff", label: "#cfcfcf", selected: "#383838", mark: "#4cc2ff", next: "#ffffff", previous: "#606060" },
}

/** 候选窗的示意图，实际效果以输入时为准。 */
export function Preview({ renderer, theme, layout, fontSize }: { renderer: string; theme: string; layout: string; fontSize: number }) {
  const isSystemDark = useSyncExternalStore(subscribe, () => query.matches)
  const color = colors[theme === "dark" || (theme !== "light" && isSystemDark) ? "dark" : "light"]
  const isVertical = layout === "vertical"
  const isClassic = renderer === "classic"
  // 小狼毫的字号以磅为单位。
  const size = isClassic ? (fontSize * 96) / 72 : fontSize
  const px = (value: number) => (value * size) / 14
  return (
    <div
      aria-hidden
      className={cn("flex w-fit border bg-clip-padding shadow-lg", isVertical && "flex-col")}
      style={{ background: color.back, borderColor: color.border, color: color.text, borderRadius: isClassic ? 8 : px(8), fontSize: size, lineHeight: `${px(26)}px`, fontFamily: '"Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", sans-serif' }}
    >
      <div className={cn("flex", isVertical && "flex-col")} style={{ padding: px(4), gap: isClassic ? px(isVertical ? 4 : 14) : px(4) }}>
        {["你好", "你号", "拟好", "你", "尼", "呢"].map((text, index) => (
          <div key={text} className="relative flex" style={{ minWidth: isClassic ? 0 : px(62), paddingLeft: px(12), paddingRight: px(isClassic ? 12 : 6), gap: px(6), borderRadius: px(4), background: index === 0 ? color.selected : undefined }}>
            {index === 0 && <span className="absolute left-0 top-1/2 -translate-y-1/2 rounded-full" style={{ width: px(3), height: px(16), background: color.mark }} />}
            <span style={{ color: color.label }}>{index + 1}</span>
            <span>{text}</span>
          </div>
        ))}
      </div>
      {!isClassic && (
        <div className={cn("flex items-center justify-end", isVertical ? "border-t" : "border-l")} style={{ borderColor: color.border, margin: isVertical ? `0 ${px(3)}px` : `${px(3)}px 0`, padding: px(2) }}>
          {[color.previous, color.next].map((fill, index) => (
            <span key={index} className="flex items-center justify-center" style={{ width: px(24), height: px(26) }}>
              <svg viewBox="0 0 8 8" width={px(8)} height={px(8)} fill={fill}><path d={index ? "M2 .8 6.5 4 2 7.2z" : "M6 .8 1.5 4 6 7.2z"} /></svg>
            </span>
          ))}
        </div>
      )}
    </div>
  )
}
