import { useCallback, useEffect, useId, useState } from "react"
import { IconFileText } from "@tabler/icons-react"
import { Card, Note } from "@/components/form"
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle, AlertDialogTrigger } from "@/components/ui/alert-dialog"
import { Button } from "@/components/ui/button"
import { Empty, EmptyHeader, EmptyMedia, EmptyTitle } from "@/components/ui/empty"
import { Switch } from "@/components/ui/switch"
import { api, type LogEntry } from "@/lib/api"
import { useStore } from "@/lib/store"
import { formatSecond } from "@/lib/time"
import { cn } from "@/lib/utils"

/** 名称与 app_windows.go 的 Logs 一致：设置窗口和后台程序各有一份日志。 */
const sources: Record<string, string> = { settings: "设置", background: "后台" }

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
    <section>
      <div className="mb-3 flex items-center gap-2">
        <Switch id={id} checked={onlyProblems} onCheckedChange={setOnlyProblems} />
        <label htmlFor={id} className="flex-1 font-semibold">只看错误</label>
        <Button variant="outline" disabled={visible.length === 0} onClick={() => run(() => api.ExportLogs(onlyProblems))}>导出</Button>
        <AlertDialog>
          <AlertDialogTrigger asChild><Button variant="outline" className="text-destructive" disabled={entries.length === 0}>清空</Button></AlertDialogTrigger>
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
      <Card>
        {visible.length === 0 ? (
          <Empty className="py-14">
            <EmptyHeader>
              <EmptyMedia variant="icon"><IconFileText /></EmptyMedia>
              <EmptyTitle>{onlyProblems ? "没有错误日志" : "没有日志"}</EmptyTitle>
            </EmptyHeader>
          </Empty>
        ) : (
          <ul className="divide-y">
            {visible.map((entry, index) => (
              <li key={`${entry.time}-${index}`} className="grid grid-cols-[104px_36px_minmax(0,1fr)] gap-3 py-3.5 text-[13px] leading-5 select-text">
                <time className="tabular-nums text-muted-foreground">{formatSecond(entry.time)}</time>
                <span className={entry.problem ? "text-destructive" : "text-success"}>{sources[entry.source] ?? entry.source}</span>
                <span className={cn("break-words whitespace-pre-wrap", entry.problem && "text-destructive")}>{entry.text}</span>
              </li>
            ))}
          </ul>
        )}
      </Card>
      <Note>记录修改选项、部署、同步和更新的时间与结果，不包含输入和剪贴板的内容。</Note>
    </section>
  )
}
