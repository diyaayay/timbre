import { useEffect, useState, type ReactNode } from 'react'
import {
  applyEffects,
  defaultSettings,
  enabledEffects,
  hzToSlider,
  sliderToHz,
  type EffectSettings,
} from '../audio/effects'
import { uploadRecording, type Recording } from '../lib/api'
import type { Clip } from '../lib/useClip'
import { wasmReady } from '../lib/wasm'
import { Button } from './Button'
import { EffectAssistant } from './EffectAssistant'

export type Processed = { samples: Float32Array; wav: Uint8Array; url: string }

type Props = {
  recording: Recording
  clip: Clip | null
  canSuggest: boolean
  onSaved: (recording: Recording) => void
  /** The processed clip for the current settings, or null when none are on. */
  onProcessed: (processed: Processed | null) => void
}

// Long enough that dragging a slider does not run the effects on every
// step, short enough that the result feels immediate on release.
const SETTLE_MS = 250

/**
 * Effects for a saved clip, run in the browser by the Rust crate. The
 * processed clip follows the controls, so "With effects" in the player is
 * always what the sliders say. "Save" uploads it as a new recording; the
 * original is never modified.
 */
export function EffectsPanel({ recording, clip, canSuggest, onSaved, onProcessed }: Props) {
  const [settings, setSettings] = useState<EffectSettings>(defaultSettings)
  const [processed, setProcessed] = useState<Processed | null>(null)
  const [busy, setBusy] = useState<'processing' | 'saving' | null>(null)
  const [error, setError] = useState<string | null>(null)
  const on = enabledEffects(settings)

  useEffect(() => {
    if (!clip || on.length === 0) {
      setProcessed(null)
      setBusy((b) => (b === 'processing' ? null : b))
      return
    }
    let cancelled = false
    setBusy('processing')
    const timer = window.setTimeout(async () => {
      try {
        const kit = await wasmReady
        const out = applyEffects(kit, clip.samples, clip.sampleRate, settings)
        const wav = kit.encode_wav(out, clip.sampleRate)
        if (cancelled) return
        const url = URL.createObjectURL(new Blob([wav as BlobPart], { type: 'audio/wav' }))
        setProcessed({ samples: out, wav, url })
        setError(null)
      } catch (e) {
        if (!cancelled) setError(e instanceof Error ? e.message : String(e))
      } finally {
        if (!cancelled) setBusy(null)
      }
    }, SETTLE_MS)
    return () => {
      cancelled = true
      window.clearTimeout(timer)
    }
    // `on` is derived from `settings`, so it is not listed.
  }, [clip, settings])

  // Hand the result to the player, and release the object URL when it is
  // replaced: they are not garbage collected.
  useEffect(() => {
    onProcessed(processed)
    return () => {
      if (processed) URL.revokeObjectURL(processed.url)
    }
  }, [processed])

  const update = (patch: Partial<EffectSettings>) => setSettings((s) => ({ ...s, ...patch }))

  const save = async () => {
    if (!processed) return
    setBusy('saving')
    setError(null)
    try {
      const suffix = ` (${on.join(', ')})`
      // The API caps titles at 120 characters; trim the original, keep the suffix.
      const title = recording.title.slice(0, 120 - suffix.length) + suffix
      onSaved(await uploadRecording(processed.wav, title))
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setBusy(null)
    }
  }

  return (
    <div className="flex flex-wrap items-start gap-6">
      {canSuggest && <EffectAssistant recordingId={recording.id} onSettings={setSettings} />}

      <section className="flex min-w-0 flex-1 basis-80 flex-col gap-3.5 rounded-xl border border-hairline bg-canvas-soft p-5">
        <h2 className="text-base font-semibold text-ink">Effects</h2>

        <Group title="Filter" on={settings.filter !== 'none'}>
          <label className="block text-[13px] text-body">
            Type
            <select
              value={settings.filter}
              onChange={(e) => update({ filter: e.target.value as EffectSettings['filter'] })}
              className="mt-1.5 block min-h-11 w-full rounded-lg border border-hairline-strong bg-canvas px-3 text-sm text-ink"
            >
              <option value="none">None</option>
              <option value="highpass">High-pass (cut rumble)</option>
              <option value="lowpass">Low-pass (cut hiss)</option>
            </select>
          </label>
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
        </Group>

        <Group title="Echo" on={settings.echo} onToggle={(echo) => update({ echo })}>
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
        </Group>

        <Group
          title="Normalize"
          on={settings.normalize}
          onToggle={(normalize) => update({ normalize })}
        >
          <Slider
            label="Target peak"
            value={settings.targetPeak}
            min={0.1}
            max={1}
            step={0.05}
            display={settings.targetPeak.toFixed(2)}
            disabled={!settings.normalize}
            onChange={(targetPeak) => update({ targetPeak })}
          />
        </Group>

        {error && <p className="text-sm text-danger">{error}</p>}

        <div className="flex flex-wrap items-center justify-between gap-2.5 border-t border-hairline pt-3.5">
          <span className="text-[13px] text-body" aria-live="polite">
            {!clip
              ? 'Loading the clip…'
              : busy === 'processing'
                ? 'Processing…'
                : on.length === 0
                  ? 'No effects on.'
                  : `${on.length} ${on.length === 1 ? 'effect' : 'effects'} on. The original stays as it is.`}
          </span>
          <div className="flex flex-wrap gap-2">
            <Button onClick={() => setSettings(defaultSettings)} disabled={busy === 'saving'}>
              Reset
            </Button>
            <Button primary onClick={save} disabled={!processed || busy !== null}>
              {busy === 'saving' ? 'Saving…' : 'Save as new recording'}
            </Button>
          </div>
        </div>
      </section>
    </div>
  )
}

type GroupProps = {
  title: string
  on: boolean
  /** Omitted for the filter, which is switched by its type menu. */
  onToggle?: (on: boolean) => void
  children: ReactNode
}

function Group({ title, on, onToggle, children }: GroupProps) {
  const pill = `inline-flex h-6 items-center rounded-full px-2.5 text-[11px] font-medium ${
    on ? 'bg-ok/15 text-ok' : 'bg-hairline text-body'
  }`
  return (
    <fieldset className="flex flex-col gap-3 rounded-[10px] border border-hairline p-3.5">
      <legend className="sr-only">{title}</legend>
      <div className="flex items-center justify-between">
        <h3 className="text-sm font-semibold text-ink" aria-hidden>
          {title}
        </h3>
        {onToggle ? (
          <button
            type="button"
            role="switch"
            aria-checked={on}
            aria-label={title}
            onClick={() => onToggle(!on)}
            // Padding makes the touch target 44px while the pill stays small.
            className="-m-2.5 p-2.5 focus-visible:outline-none"
          >
            <span className={pill}>{on ? 'On' : 'Off'}</span>
          </button>
        ) : (
          <span className={pill}>{on ? 'On' : 'Off'}</span>
        )}
      </div>
      {children}
    </fieldset>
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
    <label className={`block text-sm ${disabled ? 'opacity-40' : ''}`}>
      <span className="flex justify-between gap-3 text-ink">
        <span>{label}</span>
        <span className="font-mono text-[13px] tabular-nums text-body">{display}</span>
      </span>
      <input
        type="range"
        value={value}
        min={min}
        max={max}
        step={step}
        disabled={disabled}
        onChange={(e) => onChange(Number(e.target.value))}
        className="mt-1 h-6 w-full accent-accent"
      />
    </label>
  )
}
