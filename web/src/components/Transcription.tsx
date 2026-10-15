import { useEffect, useState } from 'react'
import { getRecording, transcribeRecording, type Recording } from '../lib/api'

type Props = {
  recording: Recording
  enabled: boolean
  onUpdated: (recording: Recording) => void
}

const POLL_MS = 2_000

/**
 * Transcript, AI title and summary for one recording. The job runs on the
 * server; while it is pending this polls the recording every two seconds
 * and hands each update back to the list so the row re-renders.
 */
export function Transcription({ recording, enabled, onUpdated }: Props) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [open, setOpen] = useState(false)
  const status = recording.transcription_status

  useEffect(() => {
    if (status !== 'pending') return
    const timer = window.setInterval(async () => {
      try {
        const fresh = await getRecording(recording.id)
        if (fresh.transcription_status !== 'pending') onUpdated(fresh)
      } catch (e) {
        setError(e instanceof Error ? e.message : String(e))
      }
    }, POLL_MS)
    return () => window.clearInterval(timer)
  }, [status, recording.id, onUpdated])

  const start = async () => {
    setBusy(true)
    setError(null)
    try {
      onUpdated(await transcribeRecording(recording.id))
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setBusy(false)
    }
  }

  if (!enabled && status !== 'done') return null

  if (status === 'done') {
    return (
      <div className="animate-rise mt-3 rounded-md border border-hairline bg-canvas-soft p-3 text-sm">
        {recording.ai_title && <div className="font-medium text-ink">{recording.ai_title}</div>}
        {recording.summary && <p className="mt-1 text-body">{recording.summary}</p>}
        {recording.transcript && (
          <div className="mt-2">
            <button onClick={() => setOpen((o) => !o)} className="text-xs text-link">
              {open ? 'Hide transcript' : 'Show transcript'}
            </button>
            {open && (
              <p className="mt-2 whitespace-pre-wrap text-xs text-body">{recording.transcript}</p>
            )}
          </div>
        )}
      </div>
    )
  }

  return (
    <div className="mt-2 flex items-center gap-3 text-xs">
      {status === 'pending' ? (
        <span className="text-mute">Transcribing…</span>
      ) : (
        <button onClick={start} disabled={busy} className="text-link disabled:opacity-50">
          {status === 'failed' ? 'Retry transcription' : 'Transcribe and summarise'}
        </button>
      )}
      {status === 'failed' && recording.transcription_error && (
        <span className="text-red-500">{recording.transcription_error}</span>
      )}
      {error && <span className="text-red-500">{error}</span>}
    </div>
  )
}
