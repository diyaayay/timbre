import { useEffect, useState } from 'react'
import { useRecorder, type Clip } from '../audio/useRecorder'
import { uploadRecording, type Recording } from '../lib/api'
import { wasmReady } from '../lib/wasm'
import { formatDuration } from '../lib/format'
import { Button } from './Button'

type Props = { onSaved: (recording: Recording) => void }

/**
 * Record, review, save. Three phases:
 *   idle       -> one big Record button
 *   recording  -> level meter, timer, Stop
 *   review     -> local playback of the take, a title, Save or Discard
 */
export function Recorder({ onSaved }: Props) {
  const rec = useRecorder()
  const [take, setTake] = useState<Clip | null>(null)
  const [preview, setPreview] = useState<string | null>(null)
  const [title, setTitle] = useState('')
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState<string | null>(null)

  // Encode the take to WAV once for local preview; the same bytes get uploaded.
  const [wav, setWav] = useState<Uint8Array | null>(null)
  useEffect(() => {
    if (!take) return
    let url: string | null = null
    let cancelled = false
    void wasmReady.then((kit) => {
      if (cancelled) return
      const bytes = kit.encode_wav(take.samples, take.sampleRate)
      url = URL.createObjectURL(new Blob([bytes as BlobPart], { type: 'audio/wav' }))
      setWav(bytes)
      setPreview(url)
    })
    return () => {
      cancelled = true
      if (url) URL.revokeObjectURL(url)
    }
  }, [take])

  const reset = () => {
    setTake(null)
    setWav(null)
    setPreview(null)
    setTitle('')
    setError(null)
    setNotice(null)
  }

  const onStop = async () => {
    const clip = await rec.stop()
    if (clip && clip.samples.length > 0) setTake(clip)
  }

  // The hook cannot call `stop` on itself from inside an event handler
  // without the clip going nowhere, so interruptions come out as state and
  // the component finishes the take.
  const [notice, setNotice] = useState<string | null>(null)
  useEffect(() => {
    if (!rec.interruption || rec.status !== 'recording') return
    setNotice(rec.interruption)
    void onStop()
    // Deliberately keyed on the interruption, not on `onStop`, which is a
    // fresh closure every render and would re-fire this.
  }, [rec.interruption, rec.status])

  const onSave = async () => {
    if (!wav) return
    setSaving(true)
    setError(null)
    try {
      onSaved(await uploadRecording(wav, title))
      reset()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setSaving(false)
    }
  }

  if (take) {
    return (
      <section className="rounded-lg border border-hairline p-5">
        <h2 className="mb-3 text-sm font-medium text-ink">
          New take · {formatDuration((take.samples.length / take.sampleRate) * 1000)}
        </h2>
        {notice && <p className="mb-3 text-sm text-mute">{notice}</p>}
        {preview && <audio controls src={preview} className="mb-4 w-full" />}
        <input
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          placeholder="Title (optional, defaults to Recording 1, 2, 3…)"
          maxLength={120}
          className="mb-4 w-full rounded-md border border-hairline bg-canvas px-3 py-2 text-sm text-ink placeholder:text-mute focus:border-link focus:outline-none"
        />
        <div className="flex gap-2">
          <Button primary onClick={onSave} disabled={saving || !wav}>
            {saving ? 'Saving…' : 'Save'}
          </Button>
          <Button onClick={reset} disabled={saving}>
            Discard
          </Button>
        </div>
        {error && <p className="mt-3 text-sm text-red-500">{error}</p>}
      </section>
    )
  }

  const recording = rec.status === 'recording'
  return (
    <section className="rounded-lg border border-hairline p-5">
      <div className="flex items-center gap-4">
        <Button
          primary={!recording}
          onClick={recording ? onStop : rec.start}
          disabled={rec.status === 'starting'}
        >
          {rec.status === 'starting' ? 'Starting…' : recording ? 'Stop' : 'Record'}
        </Button>
        {recording && (
          <>
            <Meter level={rec.level} />
            <span className="font-mono text-sm tabular-nums text-mute">
              {formatDuration(rec.seconds * 1000)}
            </span>
          </>
        )}
        {!recording && rec.status === 'idle' && (
          <span className="text-sm text-mute">Mono, 48 kHz, 16-bit WAV</span>
        )}
      </div>
      {rec.error && <p className="mt-3 text-sm text-red-500">{rec.error}</p>}
    </section>
  )
}

// RMS of a full-scale sine is 0.71, speech peaks far lower, so the bar is
// scaled to make normal talking fill about half of it.
function Meter({ level }: { level: number }) {
  const width = Math.min(100, Math.round(level * 300))
  return (
    <div
      role="meter"
      aria-label="input level"
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={width}
      className="h-2 w-40 overflow-hidden rounded-full bg-hairline"
    >
      <div className="h-full bg-link transition-[width] duration-75" style={{ width: `${width}%` }} />
    </div>
  )
}
