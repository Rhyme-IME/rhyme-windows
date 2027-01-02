import { IconChevronRight, IconCloudUpload, IconCode, IconDownload, IconExternalLink, IconFileText, IconInfoCircle, IconLicense, IconMessageExclamation, IconWorld, type Icon } from "@tabler/icons-react"
import logo from "@/assets/logo.svg"
import { Section } from "@/components/form"
import { AboutWaves } from "@/components/waves"
import { openLink } from "@/lib/api"
import { useStore } from "@/lib/store"

const organization = "https://github.com/Rhyme-IME"
const repository = `${organization}/rhyme-windows`

export function AboutPage({ open }: { open(page: string): void }) {
  const { version } = useStore()
  return (
    <>
      <div className="relative overflow-hidden rounded-2xl bg-about px-4 py-8 text-center">
        <AboutWaves />
        <div className="relative">
          <img src={logo} alt="" className="mx-auto size-19 drop-shadow-lg" />
          <h2 className="mt-3.5 text-[22px] leading-8 font-semibold">韵输入法</h2>
          <p className="mt-1 text-[13px] text-muted-foreground">Rime 引擎 · 万象拼音</p>
          <p className="mt-2.5 text-xs font-medium text-primary select-text">Rhyme for Windows · {version}</p>
        </div>
      </div>
      <Section title="项目与支持" icon={IconWorld}>
        <Link icon={IconCode} title="源代码" url={repository} />
        <Link icon={IconCloudUpload} title="同步服务端" url={`${organization}/rhyme-webdav`} />
        <Link icon={IconMessageExclamation} title="反馈问题" url={`${repository}/issues`} />
      </Section>
      <Section title="应用信息" icon={IconInfoCircle}>
        <Jump icon={IconDownload} title="版本与更新" onClick={() => open("update")} />
        <Jump icon={IconFileText} title="日志" onClick={() => open("log")} />
        <Link icon={IconLicense} title="开源许可" detail="GPL-3.0" url={`${repository}/blob/HEAD/LICENSE`} />
      </Section>
    </>
  )
}

const rowClass = "flex min-h-12.5 w-full items-center gap-3 rounded-md text-left outline-none transition-colors hover:text-primary focus-visible:ring-2 focus-visible:ring-ring"

function Content({ icon: Icon, title, detail, tail: Tail }: { icon: Icon; title: string; detail?: string; tail: Icon }) {
  return (
    <>
      <Icon aria-hidden size={19} stroke={1.8} className="shrink-0 text-primary" />
      <span className="flex-1">{title}</span>
      {detail && <span className="text-[13px] text-muted-foreground">{detail}</span>}
      <Tail aria-hidden size={17} stroke={1.8} className="shrink-0 text-muted-foreground" />
    </>
  )
}

function Link({ url, ...props }: { icon: Icon; title: string; detail?: string; url: string }) {
  return <a href={url} className={rowClass} onClick={(event) => { event.preventDefault(); openLink(url) }}><Content {...props} tail={IconExternalLink} /></a>
}

function Jump({ onClick, ...props }: { icon: Icon; title: string; onClick(): void }) {
  return <button type="button" className={rowClass} onClick={onClick}><Content {...props} tail={IconChevronRight} /></button>
}
