import type { ButtonHTMLAttributes } from 'react'

type Props = { primary?: boolean } & ButtonHTMLAttributes<HTMLButtonElement>

export function Button({ primary, children, ...rest }: Props) {
  const look = primary
    ? 'bg-ink text-canvas hover:opacity-90'
    : 'border border-hairline-strong text-ink hover:bg-canvas-soft'
  return (
    <button
      {...rest}
      className={`rounded-md px-4 py-2 text-sm font-medium transition duration-150 active:scale-[0.97] focus-visible:ring-2 focus-visible:ring-link focus-visible:outline-none disabled:cursor-not-allowed disabled:opacity-50 disabled:active:scale-100 ${look}`}
    >
      {children}
    </button>
  )
}
