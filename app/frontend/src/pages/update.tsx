import { IconDownload, IconFolder, IconRefresh } from "@tabler/icons-react"
import { Card, Row, Section } from "@/components/form"
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle, AlertDialogTrigger } from "@/components/ui/alert-dialog"
import { Button } from "@/components/ui/button"
import { api, type Task } from "@/lib/api"
import { useStore } from "@/lib/store"
import { formatMinute } from "@/lib/time"
import { PreferenceToggle } from "@/pages/sync"

export function UpdatePage() {
  const { version, wanxiang, hasModel, autoUpdate, updates, previous, status, run } = useStore()
  const isBusy = status.step !== ""
  const hasChecked = new Date(updates.time).getFullYear() > 2000
  const next = (item: { version: string } | null) => item ? ` → ${item.version}` : ""
  // 没有安装语法模型时，updates.model 是可以下载的版本，不算更新。
  const hasUpdates = updates.app !== null || updates.wanxiang !== null || (hasModel && updates.model !== null)
  return (
    <>
      <Card>
        <Row title={hasUpdates ? "有可用更新" : hasChecked ? "已是最新版本" : "尚未检查更新"} detail={hasChecked ? `上次检查：${formatMinute(updates.time)}` : "检查程序、万象拼音和语法模型的新版本"}>
          <TaskButton task="check" variant="default">检查更新</TaskButton>
        </Row>
      </Card>
      <Section title="版本管理" icon={IconDownload} footer="新版本的万象会先在临时目录试运行，通过后才切换，失败时继续使用原来的版本。个人词频和配置不受影响。">
        <Row title="程序" detail={version + next(updates.app)}>
          {updates.app ? <TaskButton task="app">更新</TaskButton> : hasChecked && <span className="text-[13px] text-success">最新</span>}
        </Row>
        <Row title="万象拼音标准版" detail={(wanxiang || "未知版本") + next(updates.wanxiang)}>
          {previous && <TaskButton task="revert">退回 {previous}</TaskButton>}
          {updates.wanxiang && <TaskButton task="wanxiang">更新</TaskButton>}
        </Row>
        <Row title="语法模型" detail={hasModel ? `已安装${updates.model ? "，有新版本" : ""}` : "未安装，约 384 MB，提高长句的准确度"}>
          {!hasModel && <TaskButton task="model">下载</TaskButton>}
          {hasModel && <RemoveModel />}
          {hasModel && updates.model && <TaskButton task="model">更新</TaskButton>}
        </Row>
      </Section>
      <Section title="更新偏好" icon={IconRefresh}>
        <PreferenceToggle name="autoUpdate" title="自动更新万象" detail="每天检查一次，停止打字后切换" isOn={autoUpdate} />
      </Section>
      <Section title="高级" icon={IconFolder}>
        <Row title="用户目录" detail="手动修改配置文件后，需要重新部署">
          <Button variant="outline" onClick={() => run(api.OpenUserDirectory)}>打开</Button>
          <Button variant="outline" disabled={isBusy} onClick={() => run(api.Deploy)}>重新部署</Button>
        </Row>
        <Row title="第三方许可">
          <Button variant="outline" onClick={() => run(api.OpenNotices)}>查看</Button>
        </Row>
      </Section>
    </>
  )
}

function TaskButton({ task, variant = "outline", children }: { task: Task; variant?: "outline" | "default"; children: React.ReactNode }) {
  const { status, update } = useStore()
  return <Button variant={variant} disabled={status.step !== ""} onClick={() => void update(() => api.Run(task))}>{children}</Button>
}

function RemoveModel() {
  const { status, update } = useStore()
  return (
    <AlertDialog>
      <AlertDialogTrigger asChild><Button variant="outline" className="text-destructive" disabled={status.step !== ""}>删除</Button></AlertDialogTrigger>
      <AlertDialogContent>
        <AlertDialogHeader>
          <AlertDialogTitle>删除语法模型？</AlertDialogTitle>
          <AlertDialogDescription>再次使用时需要重新下载，约 384 MB。</AlertDialogDescription>
        </AlertDialogHeader>
        <AlertDialogFooter>
          <AlertDialogCancel>取消</AlertDialogCancel>
          <AlertDialogAction variant="destructive" onClick={() => void update(() => api.Run("remove-model"))}>删除</AlertDialogAction>
        </AlertDialogFooter>
      </AlertDialogContent>
    </AlertDialog>
  )
}
