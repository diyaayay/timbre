import { useEffect, useState } from 'react'
import { useRecorder, type Clip } from '../audio/useRecorder'
import { uploadRecording, type Recording } from '../lib/api'
import { wasmReady } from '../lib/wasm'
import { formatDuration } from '../lib/format'
import { paths } from '../lib/navigate'
import { Button, buttonClass } from './Button'
import { Link } from './Link'
import { Meter } from './Meter'
import { Player } from './Player'

type Props = { onSaved: (recording: Recording) => void }

// Set by the Record button in the top bar, so arriving on this page from
// that click starts the microphone at once. Opening the page any other way
// (a reload, a pasted link) waits for a click, as browsers expect.
let armed = false
export function armRecorder() {
  armed = true
}

/**
 * Record, review, save. Three phases:
 *   idle       -> one big Record button
 *   recording  -> timer, level meter, Stop
 *   review     -> local playback of the take, a title, Save or Discard
 */
export function Recorder({ onSaved }: Props) {
  const rec = useRecorder()
  const [take, setTake] = useState<Clip | null>(null)
  const [preview, setPreview] = useState<string | null>(null)
  const [title, setTitle] = useState('')
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    if (!armed) return
    armed = false
    void rec.start()
    // Runs once on arrival; `rec.start` is stable.
  }, [rec.start])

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
    const durationMs = (take.samples.length / take.sampleRate) * 1000
    return (
      <>
        <div>
          <h1 className="font-display text-2xl font-semibold tracking-tight text-ink sm:text-3xl">
            New take
          </h1>
          <p className="mt-1 font-mono text-[13px] text-mute">
            {formatDuration(durationMs)} · not saved yet
          </p>
        </div>
        {notice && <p className="text-sm text-body">{notice}</p>}
        {preview && (
          <Player
            src={preview}
            samples={take.samples}
            durationMs={durationMs}
            label="waveform of the new take"
          />
        )}
        <section className="flex max-w-2xl flex-col gap-3 rounded-xl border border-hairline bg-canvas-soft p-5">
          <label htmlFor="take-title" className="text-sm text-ink">
            Title
          </label>
          <input
            id="take-title"
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="Optional. Defaults to Recording 1, 2, 3"
            maxLength={120}
            className="min-h-11 w-full rounded-lg border border-hairline-strong bg-canvas px-3 text-sm text-ink placeholder:text-mute focus:border-link focus:outline-none"
          />
          <div className="flex flex-wrap gap-2">
            <Button primary onClick={onSave} disabled={saving || !wav}>
              {saving ? 'Saving…' : 'Save'}
            </Button>
            <Button onClick={reset} disabled={saving}>
              Discard
            </Button>
          </div>
          {error && <p className="text-sm text-danger">{error}</p>}
        </section>
      </>
    )
  }

  const recording = rec.status === 'recording'
  const starting = rec.status === 'starting'
  return (
    <section className="flex flex-col items-center gap-7 rounded-xl border border-hairline bg-canvas-soft px-4 py-8 text-center sm:p-10">
      <p
        className={`inline-flex items-center gap-2 text-sm ${recording ? 'text-danger' : 'text-mute'}`}
        aria-live="polite"
      >
        {recording && (
          <span className="animate-pulse-dot h-2 w-2 rounded-full bg-record" aria-hidden />
        )}
        {recording ? 'Recording' : starting ? 'Starting the microphone…' : 'Ready to record'}
      </p>
      <p className="font-mono text-6xl leading-none tracking-tight text-ink tabular-nums sm:text-[88px]">
        {formatDuration(rec.seconds * 1000)}
      </p>
      <div className="flex w-full flex-wrap items-center justify-center gap-4">
        <span className="text-[13px] text-mute">Level</span>
        <Meter level={recording ? rec.level : 0} className="w-full max-w-xs" />
      </div>
      {recording ? (
        <button onClick={onStop} className={buttonClass('primary', 'min-h-13 px-7')}>
          <span className="h-3 w-3 rounded-sm bg-record" aria-hidden />
          Stop
        </button>
      ) : (
        <div className="flex flex-wrap justify-center gap-3">
          <button
            onClick={rec.start}
            disabled={starting}
            className={buttonClass('record', 'min-h-13 px-7')}
          >
            <span className="h-2.5 w-2.5 rounded-full bg-white" aria-hidden />
            {starting ? 'Starting…' : 'Record'}
          </button>
          <Link to={paths.app} className={buttonClass('ghost', 'min-h-13')}>
            Cancel
          </Link>
        </div>
      )}
      {rec.error && <p className="text-sm text-danger">{rec.error}</p>}
      <p className="text-[13px] text-mute">
        Mono, 48 kHz, 16-bit WAV. Nothing is uploaded until you save.
      </p>
    </section>
  )
}
