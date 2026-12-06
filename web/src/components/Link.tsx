import type { AnchorHTMLAttributes, MouseEvent } from 'react'
import { navigate } from '../lib/navigate'

type Props = { to: string } & Omit<AnchorHTMLAttributes<HTMLAnchorElement>, 'href'>

/**
 * A real anchor, so it can be opened in a new tab or copied, that moves
 * within the app without a reload on a plain click.
 */
export function Link({ to, onClick, children, ...rest }: Props) {
  const go = (e: MouseEvent<HTMLAnchorElement>) => {
    onClick?.(e)
    if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey) return
    e.preventDefault()
    navigate(to)
  }
  return (
    <a href={to} onClick={go} {...rest}>
      {children}
    </a>
  )
}
