import { useCallback, useEffect, useId, useState } from "react"
import { IconFileText } from "@tabler/icons-react"
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle, AlertDialogTrigger } from "@/components/ui/alert-dialog"
import { Button } from "@/components/ui/button"
import { Empty, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty"
import { ScrollArea } from "@/components/ui/scroll-area"
import { Switch } from "@/components/ui/switch"
import { api, type LogEntry } from "@/lib/api"
import { useStore } from "@/lib/store"
import { cn } from "@/lib/utils"

export function LogPage() {
  const { run } = useStore()
  const [entries, setEntries] = useState<LogEntry[]>([])
  const [onlyProblems, setOnlyProblems] = useState(false)
  const id = useId()
  const reload = useCallback(async () => setEntries(await api.Logs()), [])

  useEffect(() => {
    run(reload)
    const timer = setInterval(() => run(reload), 2000)
    return () => clearInterval(timer)
  }, [run, reload])

  const visible = onlyProblems ? entries.filter((entry) => entry.problem) : entries
  return (
    <div className="flex min-h-0 flex-1 flex-col">
      {visible.length === 0 ? (
        <Empty>
          <EmptyHeader>
            <EmptyMedia variant="icon"><IconFileText /></EmptyMedia>
            <EmptyTitle>没有日志</EmptyTitle>
            <EmptyDescription>记录修改选项和部署的时间与结果，不包含输入的内容。</EmptyDescription>
          </EmptyHeader>
        </Empty>
      ) : (
        <ScrollArea className="min-h-0 flex-1">
          <ul className="divide-y px-6">
            {visible.map((entry, index) => (
              <li key={`${entry.time}-${index}`} className="flex gap-3 py-2 select-text">
                <time className="shrink-0 tabular-nums text-muted-foreground">{formatTime(entry.time)}</time>
                <span className={cn("min-w-0 break-words whitespace-pre-wrap", entry.problem && "text-destructive")}>{entry.text}</span>
              </li>
            ))}
          </ul>
        </ScrollArea>
      )}
      <div className="flex items-center gap-2 border-t px-6 py-3">
        <Switch id={id} checked={onlyProblems} onCheckedChange={setOnlyProblems} />
        <label htmlFor={id} className="flex-1">只看错误</label>
        <Button variant="outline" disabled={visible.length === 0} onClick={() => run(() => api.ExportLogs(onlyProblems))}>导出</Button>
        <AlertDialog>
          <AlertDialogTrigger asChild><Button variant="outline" disabled={entries.length === 0}>清空</Button></AlertDialogTrigger>
          <AlertDialogContent>
            <AlertDialogHeader>
              <AlertDialogTitle>清空全部日志？</AlertDialogTitle>
              <AlertDialogDescription>清空后无法恢复。</AlertDialogDescription>
            </AlertDialogHeader>
            <AlertDialogFooter>
              <AlertDialogCancel>取消</AlertDialogCancel>
              <AlertDialogAction variant="destructive" onClick={() => run(async () => { await api.ClearLogs(); await reload() })}>清空</AlertDialogAction>
            </AlertDialogFooter>
          </AlertDialogContent>
        </AlertDialog>
      </div>
    </div>
  )
}

function formatTime(text: string) {
  const time = new Date(text)
  const pad = (value: number) => String(value).padStart(2, "0")
  return `${pad(time.getMonth() + 1)}-${pad(time.getDate())} ${pad(time.getHours())}:${pad(time.getMinutes())}:${pad(time.getSeconds())}`
}
