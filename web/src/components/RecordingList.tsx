import { useState } from 'react'
import { audioUrl, deleteRecording, type Recording } from '../lib/api'
import { formatBytes, formatDate, formatDuration } from '../lib/format'
import { EffectsPanel } from './EffectsPanel'
import { Transcription } from './Transcription'

type Props = {
  recordings: Recording[]
  loading: boolean
  canTranscribe: boolean
  canSuggest: boolean
  onDeleted: (id: number) => void
  onSaved: (recording: Recording) => void
  onUpdated: (recording: Recording) => void
}

export function RecordingList({
  recordings,
  loading,
  canTranscribe,
  canSuggest,
  onDeleted,
  onSaved,
  onUpdated,
}: Props) {
  const [error, setError] = useState<string | null>(null)
  // At most one effects panel open at a time; it holds a decoded clip.
  const [openId, setOpenId] = useState<number | null>(null)

  if (loading) return <p className="text-sm text-mute">Loading…</p>
  if (recordings.length === 0) return <p className="text-sm text-mute">No recordings yet.</p>

  const remove = async (id: number) => {
    setError(null)
    try {
      await deleteRecording(id)
      if (openId === id) setOpenId(null)
      onDeleted(id)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }

  return (
    <>
      {error && <p className="mb-2 text-sm text-red-500">{error}</p>}
      <ul className="divide-y divide-hairline">
        {recordings.map((r) => (
          <li key={r.id} className="animate-rise py-4">
            <div className="mb-2 flex items-baseline justify-between gap-4">
              <span className="truncate font-medium text-ink">{r.title}</span>
              <span className="shrink-0 text-xs text-mute">
                {formatDuration(r.duration_ms)} · {formatBytes(r.byte_size)} ·{' '}
                {formatDate(r.inserted_at)}
              </span>
            </div>
            <div className="flex items-center gap-3">
              {/* The API serves bytes with a WAV content type, so the browser's own player works. */}
              <audio controls preload="metadata" src={audioUrl(r.id)} className="w-full" />
              <button
                onClick={() => setOpenId(openId === r.id ? null : r.id)}
                className={`shrink-0 text-xs hover:text-ink ${openId === r.id ? 'text-ink' : 'text-mute'}`}
                aria-expanded={openId === r.id}
              >
                Effects
              </button>
              <button
                onClick={() => remove(r.id)}
                className="shrink-0 text-xs text-mute hover:text-red-500"
                aria-label={`Delete ${r.title}`}
              >
                Delete
              </button>
            </div>
            <Transcription recording={r} enabled={canTranscribe} onUpdated={onUpdated} />
            {openId === r.id && (
              <EffectsPanel
                recording={r}
                canSuggest={canSuggest}
                onSaved={onSaved}
                onClose={() => setOpenId(null)}
              />
            )}
          </li>
        ))}
      </ul>
    </>
  )
}
