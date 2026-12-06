import type { ButtonHTMLAttributes } from 'react'

export type ButtonLook = 'primary' | 'accent' | 'record' | 'ghost' | 'quiet'

const looks: Record<ButtonLook, string> = {
  primary: 'bg-ink text-canvas hover:opacity-90',
  accent: 'bg-accent text-white hover:opacity-90',
  record: 'bg-record text-white hover:opacity-90',
  ghost: 'border border-hairline-strong text-ink hover:bg-canvas-soft',
  quiet: 'text-body hover:text-ink',
}

// Shared by <Button> and by links that should look like one. 44px tall so
// it is a comfortable touch target.
export function buttonClass(look: ButtonLook = 'ghost', extra = ''): string {
  return `inline-flex min-h-11 items-center justify-center gap-2 rounded-lg px-4 text-sm font-medium transition duration-150 active:scale-[0.97] focus-visible:ring-2 focus-visible:ring-link focus-visible:outline-none disabled:cursor-not-allowed disabled:opacity-50 disabled:active:scale-100 ${looks[look]} ${extra}`
}

type Props = { primary?: boolean; look?: ButtonLook } & ButtonHTMLAttributes<HTMLButtonElement>

export function Button({ primary, look, className, children, ...rest }: Props) {
  return (
    <button {...rest} className={buttonClass(look ?? (primary ? 'primary' : 'ghost'), className)}>
      {children}
    </button>
  )
}
