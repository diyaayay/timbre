import { Link } from './Link'

export function Logo({ to }: { to: string }) {
  return (
    <Link
      to={to}
      className="inline-flex min-h-11 items-center gap-2 font-display text-[19px] font-semibold text-ink"
    >
      <svg width="22" height="22" viewBox="0 0 22 22" className="text-link" aria-hidden>
        <rect x="2" y="8" width="3" height="6" rx="1.5" fill="currentColor" />
        <rect x="7" y="3" width="3" height="16" rx="1.5" fill="currentColor" />
        <rect x="12" y="6" width="3" height="10" rx="1.5" fill="currentColor" />
        <rect x="17" y="9" width="3" height="4" rx="1.5" fill="currentColor" />
      </svg>
      timbre
    </Link>
  )
}
