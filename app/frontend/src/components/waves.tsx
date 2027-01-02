const lines = (count: number, path: (index: number) => string) => Array.from({ length: count }, (_, index) => <path key={index} d={path(index)} />)

/** 侧栏底部的波纹，只作装饰。 */
export function SidebarWaves() {
  return (
    <svg aria-hidden viewBox="0 0 190 175" preserveAspectRatio="xMidYMax slice" className="pointer-events-none absolute inset-x-0 bottom-0 h-[26%] w-full">
      <circle cx="143" cy="63" r="26" fill="#9780ed" opacity=".1" />
      <path d="M0 98Q40 45 97 105T210 90V180H0" fill="#9984ee" opacity=".13" />
      <g fill="none" stroke="#9583e4" strokeWidth=".7" opacity=".32">
        {lines(17, (index) => `M-20 ${78 + index * 5}Q40 ${32 + index * 8} 94 ${103 + index * 3}T220 ${78 + index * 5}`)}
      </g>
    </svg>
  )
}

/** 关于页卡片底部的波纹，只作装饰。 */
export function AboutWaves() {
  return (
    <svg aria-hidden viewBox="0 0 440 100" preserveAspectRatio="none" className="pointer-events-none absolute inset-x-0 bottom-0 h-27.5 w-full">
      <g fill="none" stroke="#9481e3" strokeWidth=".75" opacity=".28">
        {lines(15, (index) => `M-5 ${8 + index * 5}Q110 ${114 + index * 4} 220 ${72 + index * 3}T450 ${18 + index * 6}`)}
      </g>
    </svg>
  )
}
