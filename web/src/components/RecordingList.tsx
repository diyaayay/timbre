import { useState } from 'react'
import type { Recording } from '../lib/api'
import { formatDuration } from '../lib/format'
import { paths } from '../lib/navigate'
import { Icon } from './Icon'
import { Link } from './Link'

type Props = {
  recordings: Recording[]
  loading: boolean
  error: string | null
  selectedId: number | null
}

/** The recordings, newest first, grouped by day, with a search over titles. */
export function RecordingList({ recordings, loading, error, selectedId }: Props) {
  const [query, setQuery] = useState('')
  const needle = query.trim().toLowerCase()
  const shown = needle
    ? recordings.filter((r) => (r.title + ' ' + (r.ai_title ?? '')).toLowerCase().includes(needle))
    : recordings

  const startOfToday = new Date().setHours(0, 0, 0, 0)
  const today = shown.filter((r) => new Date(r.inserted_at).getTime() >= startOfToday)
  const earlier = shown.filter((r) => new Date(r.inserted_at).getTime() < startOfToday)

  return (
    <>
      <div className="flex items-center justify-between px-2 pb-2">
        <h2 className="text-[15px] font-semibold text-ink">Recordings</h2>
        <span className="font-mono text-xs text-mute">{recordings.length}</span>
      </div>

      {recordings.length > 0 && (
        <label className="relative block">
          <span className="sr-only">Search recordings</span>
          <span className="pointer-events-none absolute top-3.5 left-3 text-mute">
            <Icon name="search" />
          </span>
          <input
            type="search"
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search recordings"
            className="min-h-11 w-full rounded-lg border border-hairline-strong bg-canvas pr-3 pl-9 text-sm text-ink placeholder:text-mute focus:border-link focus:outline-none"
          />
        </label>
      )}

      {error && <p className="px-2 pt-2 text-sm text-danger">Could not load recordings: {error}</p>}
      {loading && <p className="px-2 pt-3 text-sm text-mute">Loading…</p>}
      {!loading && recordings.length === 0 && !error && (
        <p className="px-2 pt-3 text-sm text-mute">
          No recordings yet. Your takes will be listed here.
        </p>
      )}
      {needle && shown.length === 0 && (
        <p className="px-2 pt-3 text-sm text-mute">Nothing matches "{query.trim()}".</p>
      )}

      <Group label="Today" items={today} selectedId={selectedId} />
      <Group label="Earlier" items={earlier} selectedId={selectedId} />
    </>
  )
}

function Group({
  label,
  items,
  selectedId,
}: {
  label: string
  items: Recording[]
  selectedId: number | null
}) {
  if (items.length === 0) return null
  return (
    <section aria-label={label}>
      <h3 className="px-2 pt-2.5 pb-0.5 text-xs font-normal text-mute">{label}</h3>
      <ul className="flex flex-col gap-1">
        {items.map((r) => {
          const on = r.id === selectedId
          return (
            <li key={r.id}>
              <Link
                to={paths.recording(r.id)}
                aria-current={on ? 'page' : undefined}
                className={`flex min-h-[60px] flex-col justify-center gap-1 rounded-[10px] border px-3 py-2 transition ${
                  on
                    ? 'border-accent-line bg-accent-soft'
                    : 'border-transparent hover:bg-canvas-soft'
                }`}
              >
                <span className="truncate text-sm font-medium text-ink">{r.title}</span>
                <span className="flex flex-wrap items-center gap-1.5">
                  <span className="font-mono text-xs text-mute">
                    {formatDuration(r.duration_ms)}
                  </span>
                  {r.transcription_status === 'done' && <Tag>transcript</Tag>}
                  {r.transcription_status === 'pending' && <Tag>transcribing</Tag>}
                </span>
              </Link>
            </li>
          )
        })}
      </ul>
    </section>
  )
}

function Tag({ children }: { children: string }) {
  return (
    <span className="inline-flex h-5 items-center rounded-full bg-accent-soft px-2 text-[11px] font-medium text-link ring-1 ring-accent-line">
      {children}
    </span>
  )
}
