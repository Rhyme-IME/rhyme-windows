import * as React from "react"
import { cn } from "cn"
import { ScrollArea as ScrollAreaPrimitive } from "radix-ui"

/** 全站唯一的滚动条：轨道透明，滑块离边 1px，默认粗 5px，悬停或拖动时 7px。 */
function ScrollArea({
  className,
  children,
  horizontal = false,
  ...props
}: React.ComponentProps<typeof ScrollAreaPrimitive.Root> & {
  /** 横向滚动，此时没有纵向滚动条。 */
  horizontal?: boolean
}) {
  return (
    <ScrollAreaPrimitive.Root
      data-slot="scroll-area"
      className={cn("relative", className)}
      {...props}
    >
      {/* Radix 的内容层是 display: table，会被长文本撑宽，使截断失效。 */}
      <ScrollAreaPrimitive.Viewport
        data-slot="scroll-area-viewport"
        data-horizontal={horizontal || undefined}
        className="size-full rounded-[inherit] outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50 data-horizontal:[&>div]:w-fit [&>div]:block!"
      >
        {children}
      </ScrollAreaPrimitive.Viewport>
      <ScrollAreaPrimitive.ScrollAreaScrollbar
        data-slot="scroll-area-scrollbar"
        orientation={horizontal ? "horizontal" : "vertical"}
        className={cn(
          "group/scrollbar flex touch-none justify-end select-none",
          horizontal ? "h-4 w-full flex-col px-4 pb-px" : "h-full w-4 py-4 pr-px"
        )}
      >
        {/* Radix 在滑块上写了行内宽度，粗细只能由 flex-basis 控制。 */}
        <ScrollAreaPrimitive.ScrollAreaThumb
          data-slot="scroll-area-thumb"
          className="shrink-0 grow-0 basis-[5px] rounded-full bg-foreground/20 transition-[flex-basis,background-color] group-hover/scrollbar:basis-[7px] group-hover/scrollbar:bg-foreground/30 group-active/scrollbar:basis-[7px] group-active/scrollbar:bg-foreground/30"
        />
      </ScrollAreaPrimitive.ScrollAreaScrollbar>
    </ScrollAreaPrimitive.Root>
  )
}

export { ScrollArea }
