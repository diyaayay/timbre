import { useEffect, useState } from 'react'
import {
  applyEffects,
  defaultSettings,
  enabledEffects,
  hzToSlider,
  sliderToHz,
  type EffectSettings,
} from '../audio/effects'
import { audioUrl, uploadRecording, type Recording } from '../lib/api'
import { wasmReady } from '../lib/wasm'
import { Button } from './Button'
import { EffectAssistant } from './EffectAssistant'
import { Waveform } from './Waveform'

type Props = {
  recording: Recording
  canSuggest: boolean
  onSaved: (recording: Recording) => void
  onClose: () => void
}

type Source = { samples: Float32Array; sampleRate: number }
type Processed = { samples: Float32Array; wav: Uint8Array; url: string }

/**
 * Process a saved clip in the browser. Fetches the WAV from the API, decodes
 * it in Rust, runs the chosen effects in Rust, and plays the result next to
 * the original. "Save" uploads the processed bytes as a new recording; the
 * original is never modified.
 */
export function EffectsPanel({ recording, canSuggest, onSaved, onClose }: Props) {
  const [source, setSource] = useState<Source | null>(null)
  const [settings, setSettings] = useState<EffectSettings>(defaultSettings)
  const [processed, setProcessed] = useState<Processed | null>(null)
  const [busy, setBusy] = useState<'loading' | 'processing' | 'saving' | null>('loading')
  const [error, setError] = useState<string | null>(null)

  // Load and decode once per recording.
  useEffect(() => {
    let cancelled = false
    setBusy('loading')
    setError(null)
    ;(async () => {
      try {
        const [kit, res] = await Promise.all([wasmReady, fetch(audioUrl(recording.id))])
        if (!res.ok) throw new Error(`${res.status} ${res.statusText}`)
        const decoded = kit.decode_wav(new Uint8Array(await res.arrayBuffer()))
        let src: Source
        try {
          src = { samples: decoded.samples(), sampleRate: decoded.sample_rate }
        } finally {
          decoded.free() // wasm-bindgen objects hold WASM memory until freed
        }
        if (!cancelled) setSource(src)
      } catch (e) {
        if (!cancelled) setError(e instanceof Error ? e.message : String(e))
      } finally {
        if (!cancelled) setBusy(null)
      }
    })()
    return () => {
      cancelled = true
    }
  }, [recording.id])

  // Object URLs are not garbage collected; release the previous one.
  useEffect(() => {
    return () => {
      if (processed) URL.revokeObjectURL(processed.url)
    }
  }, [processed])

  const update = (patch: Partial<EffectSettings>) => {
    setSettings((s) => ({ ...s, ...patch }))
    setProcessed(null) // settings changed; the last result no longer matches
  }

  const run = async () => {
    if (!source) return
    setBusy('processing')
    setError(null)
    // Yield once so the "Processing…" label paints before the synchronous
    // WASM work blocks the main thread.
    await new Promise((r) => setTimeout(r, 0))
    try {
      const kit = await wasmReady
      const out = applyEffects(kit, source.samples, source.sampleRate, settings)
      const wav = kit.encode_wav(out, source.sampleRate)
      const url = URL.createObjectURL(new Blob([wav as BlobPart], { type: 'audio/wav' }))
      setProcessed({ samples: out, wav, url })
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    } finally {
      setBusy(null)
    }
  }

  const save = async () => {
    if (!processed) return
    setBusy('saving')
    setError(null)
    try {
      const suffix = ` (${enabledEffects(settings).join(', ') || 'unchanged'})`
      // The API caps titles at 120 characters; trim the original, keep the suffix.
      const title = recording.title.slice(0, 120 - suffix.length) + suffix
      onSaved(await uploadRecording(processed.wav, title))
      onClose()
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setBusy(null)
    }
  }

  const seconds = source ? (source.samples.length / source.sampleRate).toFixed(1) : null

  return (
    <div className="animate-rise mt-3 rounded-lg border border-hairline bg-canvas-soft p-4">
      <div className="mb-3 flex items-center justify-between">
        <h3 className="text-sm font-medium text-ink">
          Effects
          {seconds && <span className="ml-2 font-normal text-mute">{seconds} s decoded</span>}
        </h3>
        <button onClick={onClose} className="text-xs text-mute hover:text-ink">
          Close
        </button>
      </div>

      {canSuggest && (
        <EffectAssistant
          recordingId={recording.id}
          disabled={busy !== null}
          onSettings={(suggested) => {
            setSettings(suggested)
            setProcessed(null)
          }}
        />
      )}

      <div className="grid gap-4 sm:grid-cols-3">
        <fieldset className="space-y-2">
          <legend className="text-xs font-medium text-ink">Filter</legend>
          <select
            value={settings.filter}
            onChange={(e) => update({ filter: e.target.value as EffectSettings['filter'] })}
            className="w-full rounded-md border border-hairline bg-canvas px-2 py-1 text-sm text-ink"
          >
            <option value="none">None</option>
            <option value="highpass">High-pass (cut rumble)</option>
            <option value="lowpass">Low-pass (cut hiss)</option>
          </select>
          <Slider
            label="Cutoff"
            value={hzToSlider(settings.cutoffHz)}
            min={0}
            max={1}
            step={0.01}
            display={`${settings.cutoffHz} Hz`}
            disabled={settings.filter === 'none'}
            onChange={(t) => update({ cutoffHz: sliderToHz(t) })}
          />
        </fieldset>

        <fieldset className="space-y-2">
          <legend className="text-xs font-medium text-ink">
            <Check label="Echo" checked={settings.echo} onChange={(echo) => update({ echo })} />
          </legend>
          <Slider
            label="Delay"
            value={settings.delayMs}
            min={40}
            max={800}
            step={10}
            display={`${settings.delayMs} ms`}
            disabled={!settings.echo}
            onChange={(delayMs) => update({ delayMs })}
          />
          <Slider
            label="Feedback"
            value={settings.feedback}
            min={0}
            max={0.9}
            step={0.05}
            display={settings.feedback.toFixed(2)}
            disabled={!settings.echo}
            onChange={(feedback) => update({ feedback })}
          />
          <Slider
            label="Mix"
            value={settings.mix}
            min={0}
            max={1}
            step={0.05}
            display={settings.mix.toFixed(2)}
            disabled={!settings.echo}
            onChange={(mix) => update({ mix })}
          />
        </fieldset>

        <fieldset className="space-y-2">
          <legend className="text-xs font-medium text-ink">
            <Check
              label="Normalize"
              checked={settings.normalize}
              onChange={(normalize) => update({ normalize })}
            />
          </legend>
          <Slider
            label="Peak"
            value={settings.targetPeak}
            min={0.1}
            max={1}
            step={0.05}
            display={settings.targetPeak.toFixed(2)}
            disabled={!settings.normalize}
            onChange={(targetPeak) => update({ targetPeak })}
          />
        </fieldset>
      </div>

      <div className="mt-4 flex items-center gap-2">
        <Button primary onClick={run} disabled={!source || busy !== null}>
          {busy === 'processing' ? 'Processing…' : 'Apply'}
        </Button>
        <Button onClick={save} disabled={!processed || busy !== null}>
          {busy === 'saving' ? 'Saving…' : 'Save as new recording'}
        </Button>
        {busy === 'loading' && <span className="text-sm text-mute">Loading…</span>}
      </div>

      {error && <p className="mt-3 text-sm text-red-500">{error}</p>}

      <div className="mt-4 grid gap-3 sm:grid-cols-2">
        <div>
          {source && <Waveform samples={source.samples} height={48} label="original waveform" />}
          <Player label="Original" src={audioUrl(recording.id)} />
        </div>
        <div>
          {processed ? (
            <Waveform samples={processed.samples} height={48} label="processed waveform" />
          ) : (
            <div className="h-12 rounded-md bg-canvas-soft" aria-hidden />
          )}
          <Player label="Processed" src={processed?.url ?? null} />
        </div>
      </div>
    </div>
  )
}

function Player({ label, src }: { label: string; src: string | null }) {
  return (
    <div className="mt-2">
      <div className="mb-1 text-xs text-mute">{label}</div>
      {src ? (
        <audio controls src={src} className="w-full" />
      ) : (
        <div className="flex h-[54px] items-center rounded-full bg-hairline px-4 text-xs text-mute">
          Press Apply to hear the result
        </div>
      )}
    </div>
  )
}

function Check({
  label,
  checked,
  onChange,
}: {
  label: string
  checked: boolean
  onChange: (v: boolean) => void
}) {
  return (
    <label className="inline-flex cursor-pointer items-center gap-2">
      <input type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} />
      {label}
    </label>
  )
}

type SliderProps = {
  label: string
  value: number
  min: number
  max: number
  step: number
  display: string
  disabled?: boolean
  onChange: (v: number) => void
}

function Slider({ label, value, min, max, step, display, disabled, onChange }: SliderProps) {
  return (
    <label className={`block text-xs ${disabled ? 'opacity-40' : ''}`}>
      <span className="flex justify-between text-mute">
        <span>{label}</span>
        <span className="font-mono tabular-nums">{display}</span>
      </span>
      <input
        type="range"
        value={value}
        min={min}
        max={max}
        step={step}
        disabled={disabled}
        onChange={(e) => onChange(Number(e.target.value))}
        className="w-full accent-link"
      />
    </label>
  )
}
