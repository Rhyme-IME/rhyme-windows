import { useEffect, useState, type ComponentProps, type CSSProperties } from "react"
import { IconCopy, IconMinus, IconSquare, IconX } from "@tabler/icons-react"
import { cn } from "@/lib/utils"

const toggleMaximise = () => window.runtime?.WindowToggleMaximise()

/** 可以拖动窗口的区域，双击时最大化或还原。其中的按钮要用 noDrag 排除。 */
export const dragRegion = { style: { "--wails-draggable": "drag" } as CSSProperties, onDoubleClick: toggleMaximise }
export const noDrag = { "--wails-draggable": "no-drag" } as CSSProperties

/** 代替系统标题栏。没有底色，与页面连在一起；层级高于对话框，弹出对话框时仍能移动和关闭窗口。 */
export function TitleBar() {
  const isMaximised = useMaximised()
  return (
    <div {...dragRegion} className="pointer-events-auto fixed inset-x-0 top-0 z-60 flex h-8 justify-end">
      <div className="flex" style={noDrag} onDoubleClick={(event) => event.stopPropagation()}>
        <WindowButton aria-label="最小化" onClick={() => window.runtime?.WindowMinimise()}><IconMinus size={16} stroke={1.3} /></WindowButton>
        <WindowButton aria-label={isMaximised ? "还原" : "最大化"} onClick={toggleMaximise}>
          {isMaximised ? <IconCopy size={14} stroke={1.4} className="-scale-x-100" /> : <IconSquare size={14} stroke={1.4} />}
        </WindowButton>
        <WindowButton aria-label="关闭" className="hover:bg-[#c42b1c] hover:text-white active:bg-[#c42b1c]/90" onClick={() => window.runtime?.Quit()}><IconX size={17} stroke={1.3} /></WindowButton>
      </div>
    </div>
  )
}

/** 与系统标题栏的按钮一样，不参与 Tab 切换，键盘用 Alt+F4 等系统快捷键。 */
function WindowButton({ className, ...props }: ComponentProps<"button">) {
  return <button type="button" tabIndex={-1} className={cn("flex h-8 w-11.5 items-center justify-center text-foreground outline-none transition-colors hover:bg-foreground/8 active:bg-foreground/5", className)} {...props} />
}

function useMaximised() {
  const [isMaximised, setMaximised] = useState(false)
  useEffect(() => {
    const check = async () => {
      const next = await window.runtime?.WindowIsMaximised() ?? false
      setMaximised(next)
      // 最大化后屏幕边缘不再用来缩放，否则点击右上角的关闭按钮会没有反应。
      const flags = window.wails?.flags
      if (!flags) return
      flags.enableResize = !next
      if (next && flags.resizeEdge) {
        // 指针停在边缘时用快捷键最大化，Wails 不会自己清除缩放状态和指针样式。
        flags.resizeEdge = undefined
        document.documentElement.style.removeProperty("cursor")
      }
    }
    void check()
    window.addEventListener("resize", check)
    return () => window.removeEventListener("resize", check)
  }, [])
  return isMaximised
}
