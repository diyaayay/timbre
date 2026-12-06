import type { ReactNode } from 'react'
import { buttonClass } from '../components/Button'
import { Link } from '../components/Link'
import { Logo } from '../components/Logo'
import { ThemeToggle } from '../components/ThemeToggle'
import { paths } from '../lib/navigate'

export const REPO = 'https://github.com/diyaayay/timbre'
export const AUTHOR = { name: 'Diya Solanki', github: 'https://github.com/diyaayay' }

/** Where this deployment's MCP endpoint is, so the examples are copy-ready. */
export const mcpUrl = () => `${window.location.origin}/mcp`

const navLink = 'hidden min-h-11 items-center text-[15px] text-body hover:text-ink sm:inline-flex'

export function SiteLayout({ children }: { children: ReactNode }) {
  return (
    <div className="min-h-dvh bg-canvas text-ink">
      <header className="border-b border-hairline">
        <div className="mx-auto flex max-w-[1120px] flex-wrap items-center justify-between gap-4 px-4 py-2.5 sm:px-8">
          <Logo to={paths.home} />
          <nav className="flex flex-wrap items-center gap-6" aria-label="Site">
            <Link to={paths.agents} className={navLink}>
              For agents
            </Link>
            <Link to={paths.docs} className={navLink}>
              MCP docs
            </Link>
            <a href={REPO} className={navLink}>
              GitHub
            </a>
            <Link to={paths.app} className={buttonClass('primary')}>
              Open the app
            </Link>
          </nav>
        </div>
      </header>
      <main>{children}</main>
      <footer className="border-t border-hairline">
        <div className="mx-auto flex max-w-[1120px] flex-wrap items-center justify-between gap-4 px-4 py-8 text-sm text-mute sm:px-8">
          <p>
            timbre · a personal project by{' '}
            <a href={AUTHOR.github} className="text-body underline hover:text-ink">
              {AUTHOR.name}
            </a>{' '}
            · Elixir/Phoenix, React, Rust
          </p>
          <div className="flex flex-wrap items-center gap-6">
            <Link to={paths.agents} className="inline-flex min-h-11 items-center hover:text-ink">
              For agents
            </Link>
            <Link to={paths.docs} className="inline-flex min-h-11 items-center hover:text-ink">
              MCP docs
            </Link>
            <a href={REPO} className="inline-flex min-h-11 items-center hover:text-ink">
              GitHub
            </a>
            <ThemeToggle />
          </div>
        </div>
      </footer>
    </div>
  )
}

/** A full-width band with the page's gutters. */
export function Band({
  children,
  tint,
  id,
  className = '',
}: {
  children: ReactNode
  tint?: boolean
  id?: string
  className?: string
}) {
  return (
    <section id={id} className={`border-t border-hairline ${tint ? 'bg-chrome' : ''}`}>
      <div className={`mx-auto max-w-[1120px] px-4 py-12 sm:px-8 sm:py-20 ${className}`}>
        {children}
      </div>
    </section>
  )
}

export const h2 = 'font-display text-[26px] font-semibold tracking-tight text-ink sm:text-4xl'
export const eyebrow = 'font-mono text-[13px] text-link'
