const pad = (value: number) => String(value).padStart(2, "0")

export function formatMinute(text: string): string {
  const time = new Date(text)
  return `${pad(time.getMonth() + 1)}-${pad(time.getDate())} ${pad(time.getHours())}:${pad(time.getMinutes())}`
}

export function formatSecond(text: string): string {
  return `${formatMinute(text)}:${pad(new Date(text).getSeconds())}`
}
