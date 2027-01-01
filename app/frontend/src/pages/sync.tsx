import { IconRefreshOff } from "@tabler/icons-react"
import { Empty, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty"

export function SyncPage() {
  return (
    <Empty className="min-h-80">
      <EmptyHeader>
        <EmptyMedia variant="icon"><IconRefreshOff /></EmptyMedia>
        <EmptyTitle>同步功能尚未完成</EmptyTitle>
        <EmptyDescription>词库、万象设置和剪贴板同步将在后续版本中提供。</EmptyDescription>
      </EmptyHeader>
    </Empty>
  )
}
