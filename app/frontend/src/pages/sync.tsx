import { useId, useState, type ComponentProps } from "react"
import { Row, Section } from "@/components/form"
import { AlertDialog, AlertDialogAction, AlertDialogCancel, AlertDialogContent, AlertDialogDescription, AlertDialogFooter, AlertDialogHeader, AlertDialogTitle, AlertDialogTrigger } from "@/components/ui/alert-dialog"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Switch } from "@/components/ui/switch"
import { api, type Preference } from "@/lib/api"
import { useStore } from "@/lib/store"
import { formatMinute } from "@/lib/time"
import { cn } from "@/lib/utils"

export function SyncPage() {
  const { sync, status, update } = useStore()
  const isBusy = status.step !== ""
  return (
    <>
      <Server />
      {sync.server && (
        <>
          <Section>
            <Row title="词库" detail={sync.last && <span className={cn("break-words select-text", sync.last.isFailure && "text-destructive")}>{`${formatMinute(sync.last.time)} ${sync.last.text}`}</span>}>
              <Button variant="outline" disabled={isBusy} onClick={() => void update(() => api.Run("sync"))}>立即同步</Button>
            </Row>
            <PreferenceToggle name="autoSync" title="自动同步" detail="每小时一次，停止打字后才合并词库" isOn={sync.autoSync} />
            <PreferenceToggle name="syncsSettings" title="同步万象设置" detail="“输入”和“候选”里的选项与其他设备保持一致，双拼方案和记住选词习惯除外" isOn={sync.syncsSettings} />
            <PreferenceToggle
              name="syncsClipboard" title="同步剪贴板" isOn={sync.syncsClipboard}
              detail={sync.syncsClipboard && sync.clipboardProblem ? <span className="text-destructive">{sync.clipboardProblem}</span> : "只同步文字。不能与 RimeSync 的剪贴板同步同时开启"}
            />
          </Section>
          <Device />
        </>
      )}
      <Section>
        <Row title="小狼毫的词频和设置" detail="读取小狼毫最近一次“用户资料同步”导出的快照，与现有词频合并。万象选项改为小狼毫中的取值">
          <Button variant="outline" disabled={isBusy} onClick={() => void update(() => api.Run("import"))}>导入</Button>
        </Row>
      </Section>
    </>
  )
}

function Server() {
  const { sync, status, update } = useStore()
  const [form, setForm] = useState({ server: sync.server, username: sync.username, password: "", directory: sync.directory })
  const [isConnecting, setConnecting] = useState(false)
  const isConnected = sync.server !== ""
  const field = (name: keyof typeof form) => ({ value: form[name], onChange: (event: { target: { value: string } }) => setForm({ ...form, [name]: event.target.value }) })
  const connect = async () => {
    setConnecting(true)
    if (await update(() => api.Connect(form))) setForm((current) => ({ ...current, password: "" }))
    setConnecting(false)
  }
  const isPlain = form.server.trim().toLowerCase().startsWith("http://")
  return (
    <Section title="WebDAV 服务器" footer={`${isPlain ? "地址使用 http，密码和内容在网络上不加密，只适合局域网。" : ""}密码加密保存，只有当前 Windows 用户能读取。`}>
      <form onSubmit={(event) => { event.preventDefault(); void connect() }} className="divide-y">
        <Field title="地址" placeholder="http://192.168.1.2:5005" {...field("server")} />
        <Field title="用户名" {...field("username")} />
        <Field title="密码" type="password" placeholder={isConnected ? "已保存，不修改时留空" : undefined} {...field("password")} />
        <Field title="同步目录" {...field("directory")} />
        <div className="flex gap-2 px-4 py-2.5">
          <Button type="submit" disabled={!form.server.trim() || isConnecting || status.step !== ""}>{isConnecting ? "正在连接" : isConnected ? "测试并保存" : "连接"}</Button>
          {isConnected && (
            <AlertDialog>
              <AlertDialogTrigger asChild><Button type="button" variant="outline" disabled={isConnecting || status.step !== ""}>移除账号</Button></AlertDialogTrigger>
              <AlertDialogContent>
                <AlertDialogHeader>
                  <AlertDialogTitle>移除服务器账号？</AlertDialogTitle>
                  <AlertDialogDescription>停止同步并删除保存的密码。本机词库和服务器上的文件都保留。</AlertDialogDescription>
                </AlertDialogHeader>
                <AlertDialogFooter>
                  <AlertDialogCancel>取消</AlertDialogCancel>
                  <AlertDialogAction variant="destructive" onClick={() => void update(api.Disconnect).then((isDone) => { if (isDone) setForm((current) => ({ ...current, server: "", password: "" })) })}>移除</AlertDialogAction>
                </AlertDialogFooter>
              </AlertDialogContent>
            </AlertDialog>
          )}
        </div>
      </form>
    </Section>
  )
}

function Device() {
  const { sync, update } = useStore()
  const [draft, setDraft] = useState<string>()
  const name = draft ?? sync.name
  return (
    <Section title="本机">
      <form onSubmit={(event) => { event.preventDefault(); void update(() => api.Rename(name)).then((isDone) => { if (isDone) setDraft(undefined) }) }}>
        <Field title="名称" maxLength={40} placeholder={sync.device} value={name} onChange={(event) => setDraft(event.target.value)}>
          <Button type="submit" variant="outline" disabled={name.trim() === sync.name}>保存</Button>
        </Field>
      </form>
      <Row title="设备 ID"><span className="text-muted-foreground select-text">{sync.device}</span></Row>
    </Section>
  )
}

function Field({ title, children, ...props }: { title: string } & ComponentProps<typeof Input>) {
  const id = useId()
  return (
    <Row title={title} htmlFor={id}>
      <Input id={id} className="w-72 text-sm" spellCheck={false} autoCapitalize="off" autoComplete="off" {...props} />
      {children}
    </Row>
  )
}

export function PreferenceToggle({ name, title, detail, isOn }: { name: Preference; title: string; detail?: React.ReactNode; isOn: boolean }) {
  const { update } = useStore()
  const id = useId()
  return (
    <Row title={title} detail={detail} htmlFor={id}>
      <Switch id={id} checked={isOn} onCheckedChange={(next) => void update(() => api.SetPreference(name, next))} />
    </Row>
  )
}
