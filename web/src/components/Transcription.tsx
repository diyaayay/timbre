import { useEffect, useState } from 'react'
import { getRecording, transcribeRecording, type Recording } from '../lib/api'
import { Button } from './Button'
import { Icon } from './Icon'

type Props = {
  recording: Recording
  enabled: boolean
  onUpdated: (recording: Recording) => void
}

const POLL_MS = 2_000

/**
 * Transcript, AI title and summary for one recording. The job runs on the
 * server; while it is pending this polls the recording every two seconds
 * and hands each update back so the page re-renders.
 */
export function Transcription({ recording, enabled, onUpdated }: Props) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [copied, setCopied] = useState(false)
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

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(recording.transcript ?? '')
      setCopied(true)
      setTimeout(() => setCopied(false), 1500)
    } catch {
      setError('Could not copy: the browser refused clipboard access.')
    }
  }

  const card = 'rounded-xl border border-hairline bg-canvas-soft p-6'

  if (status === 'done') {
    return (
      <div className="flex flex-wrap items-start gap-6">
        <section className={`${card} flex min-w-0 flex-[2] basis-96 flex-col gap-3.5`}>
          <div className="flex items-center justify-between gap-3">
            <h2 className="text-base font-semibold text-ink">Transcript</h2>
            {recording.transcript && (
              <Button onClick={copy} className="px-3 text-[13px]">
                <Icon name={copied ? 'check' : 'copy'} />
                {copied ? 'Copied' : 'Copy'}
              </Button>
            )}
          </div>
          {recording.transcript?.trim() ? (
            <p className="text-base leading-7 whitespace-pre-wrap text-ink">
              {recording.transcript}
            </p>
          ) : (
            <p className="text-sm text-body">No speech was found in this recording.</p>
          )}
        </section>
        <section className={`${card} flex min-w-0 flex-1 basis-72 flex-col gap-4`}>
          {recording.ai_title && (
            <div>
              <p className="text-xs text-mute">Generated title</p>
              <p className="mt-1 text-base font-semibold text-ink">{recording.ai_title}</p>
            </div>
          )}
          {recording.summary && (
            <div>
              <p className="text-xs text-mute">Summary</p>
              <p className="mt-1 text-sm text-ink">{recording.summary}</p>
            </div>
          )}
          <div className="flex flex-col items-start gap-2.5 border-t border-hairline pt-3.5">
            <p className="inline-flex items-center gap-2 text-[13px] text-ok">
              <Icon name="check" />
              Transcribed
            </p>
            {enabled && (
              <Button onClick={start} disabled={busy}>
                Transcribe again
              </Button>
            )}
            {error && <p className="text-sm text-danger">{error}</p>}
          </div>
        </section>
      </div>
    )
  }

  return (
    <section className={`${card} flex max-w-2xl flex-col items-start gap-3`}>
      <h2 className="text-base font-semibold text-ink">Transcript</h2>
      {status === 'pending' ? (
        <p className="inline-flex items-center gap-2.5 text-sm text-body" aria-live="polite">
          <span className="animate-pulse-dot h-2 w-2 rounded-full bg-link" aria-hidden />
          Transcribing. This page updates when it is done.
        </p>
      ) : enabled ? (
        <>
          <p className="text-sm text-body">
            Whisper writes the transcript, then a chat model gives it a title and a short summary.
            It runs in the background.
          </p>
          {status === 'failed' && recording.transcription_error && (
            <p className="text-sm text-danger">{recording.transcription_error}</p>
          )}
          <Button look="accent" onClick={start} disabled={busy}>
            {status === 'failed' ? 'Retry transcription' : 'Transcribe and summarise'}
          </Button>
        </>
      ) : (
        <p className="text-sm text-body">
          Transcription is not set up on this server. It needs a GROQ_API_KEY.
        </p>
      )}
      {error && <p className="text-sm text-danger">{error}</p>}
    </section>
  )
}
