import { Row, Section } from "@/components/form"
import { Button } from "@/components/ui/button"
import { api } from "@/lib/api"
import { useStore } from "@/lib/store"

export function UpdatePage() {
  const { version, wanxiang, hasModel, status, run } = useStore()
  return (
    <>
      <Section footer="检查和安装更新的功能尚未完成。">
        <Row title="程序" detail={version} />
        <Row title="万象拼音标准版" detail={wanxiang || "未知版本"} />
        <Row title="语法模型" detail={hasModel ? "已安装" : "未安装"} />
      </Section>
      <Section title="高级">
        <Row title="用户目录" detail="手动修改配置文件后，需要重新部署">
          <Button variant="outline" onClick={() => run(api.OpenUserDirectory)}>打开</Button>
          <Button variant="outline" disabled={status.step !== ""} onClick={() => run(api.Deploy)}>重新部署</Button>
        </Row>
        <Row title="第三方许可">
          <Button variant="outline" onClick={() => run(api.OpenNotices)}>查看</Button>
        </Row>
      </Section>
    </>
  )
}
