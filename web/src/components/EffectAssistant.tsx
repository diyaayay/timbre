import { useState, type FormEvent } from 'react'
import { settingsFromPlan, type EffectSettings } from '../audio/effects'
import {
  rateSuggestion,
  suggestEffects,
  type EffectPlan,
  type EffectStep,
  type Rating,
} from '../lib/api'
import { Button } from './Button'
import { Icon } from './Icon'

type Props = {
  recordingId: number
  onSettings: (settings: EffectSettings) => void
}

const examples = ['Remove the hum', 'Make it louder', 'Add a small room echo']

/**
 * Describe a sound in words and get effect settings back. The server asks a
 * model which effects to use; the answer only moves the controls beside
 * this card, so the person still sees every value and can change it.
 */
export function EffectAssistant({ recordingId, onSettings }: Props) {
  const [instruction, setInstruction] = useState('')
  const [busy, setBusy] = useState(false)
  const [plan, setPlan] = useState<EffectPlan | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [rating, setRating] = useState<Rating | null>(null)

  const ask = async (text: string) => {
    if (!text.trim() || busy) return
    setBusy(true)
    setError(null)
    setPlan(null)
    setRating(null)
    try {
      const fresh = await suggestEffects(recordingId, text)
      setPlan(fresh)
      // An answer with no steps is the model declining; leave the controls alone.
      if (fresh.steps.length > 0) onSettings(settingsFromPlan(fresh.steps))
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
  }

  const submit = (e: FormEvent) => {
    e.preventDefault()
    void ask(instruction)
  }

  // Shown as chosen at once; put back if the server did not take it.
  const rate = async (id: number, next: Rating) => {
    const previous = rating
    setRating(next)
    try {
      await rateSuggestion(id, next)
    } catch (err) {
      setRating(previous)
      setError(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <section className="flex min-w-0 flex-1 basis-80 flex-col gap-3.5 rounded-xl border border-accent-line bg-accent-soft p-5">
      <div>
        <h2 className="text-base font-semibold text-ink">Describe the sound</h2>
        <label htmlFor="ask" className="text-[13px] text-body">
          Say what should change. A model picks the settings and the server checks them.
        </label>
      </div>
      <form onSubmit={submit} className="flex flex-wrap gap-2">
        <input
          id="ask"
          type="text"
          value={instruction}
          onChange={(e) => setInstruction(e.target.value)}
          maxLength={500}
          placeholder="cut the hiss and add a light echo"
          className="min-h-11 min-w-0 flex-1 basis-48 rounded-lg border border-hairline-strong bg-canvas px-3 text-sm text-ink placeholder:text-mute focus:border-link focus:outline-none"
        />
        <Button look="accent" type="submit" disabled={busy || !instruction.trim()}>
          {busy ? 'Thinking…' : 'Suggest'}
        </Button>
      </form>
      <div className="flex flex-wrap gap-2">
        {examples.map((text) => (
          <button
            key={text}
            type="button"
            disabled={busy}
            onClick={() => {
              setInstruction(text)
              void ask(text)
            }}
            className="min-h-11 rounded-full border border-accent-line px-3 text-[13px] text-link transition hover:bg-canvas disabled:opacity-50"
          >
            {text}
          </button>
        ))}
      </div>

      <div aria-live="polite" className="flex flex-col gap-2 empty:hidden">
        {error && <p className="text-sm text-danger">{error}</p>}
        {plan && (
          <div className="flex flex-col gap-2 border-t border-accent-line pt-3.5">
            {plan.steps.length > 0 && (
              <p className="inline-flex items-center gap-2 text-[13px] text-ok">
                <Icon name="check" />
                Applied to the sliders
              </p>
            )}
            {plan.steps.map((step) => (
              <div
                key={step.effect}
                className="flex items-center justify-between gap-3 rounded-lg border border-accent-line bg-canvas px-3 py-2.5 text-sm text-ink"
              >
                <span>{stepName(step)}</span>
                <span className="font-mono text-[13px] text-link">{stepValue(step)}</span>
              </div>
            ))}
            {plan.steps.length === 0 && !plan.note && (
              <p className="text-sm text-body">No effect was suggested for that.</p>
            )}
            {plan.note && <p className="text-sm text-body">{plan.note}</p>}
            {plan.skipped.map((s, i) => (
              <p key={i} className="text-sm text-body">
                Left out {s.effect}: {s.reason}.
              </p>
            ))}
            <div className="flex flex-wrap items-center justify-between gap-2.5 pt-1">
              <span className="font-mono text-xs text-mute">
                {plan.usage.turns} model {plan.usage.turns === 1 ? 'turn' : 'turns'} ·{' '}
                {(plan.usage.prompt_tokens + plan.usage.completion_tokens).toLocaleString()} tokens
                · {(plan.usage.duration_ms / 1000).toFixed(1)} s
              </span>
              {plan.id !== null && (
                <span className="flex gap-2">
                  {(['up', 'down'] as const).map((value) => (
                    <button
                      key={value}
                      type="button"
                      aria-pressed={rating === value}
                      onClick={() => rate(plan.id!, value)}
                      className={`min-h-11 rounded-lg border px-3 text-[13px] font-medium transition ${
                        rating === value
                          ? 'border-ink bg-ink text-canvas'
                          : 'border-hairline-strong text-ink hover:bg-canvas'
                      }`}
                    >
                      {value === 'up' ? 'Helpful' : 'Not helpful'}
                    </button>
                  ))}
                </span>
              )}
            </div>
          </div>
        )}
      </div>
    </section>
  )
}

function stepName(step: EffectStep): string {
  switch (step.effect) {
    case 'high_pass':
      return 'High-pass filter'
    case 'low_pass':
      return 'Low-pass filter'
    case 'echo':
      return 'Echo'
    case 'normalize':
      return 'Normalize'
  }
}

function stepValue(step: EffectStep): string {
  switch (step.effect) {
    case 'high_pass':
    case 'low_pass':
      return `${step.params.cutoff_hz} Hz`
    case 'echo':
      return `${step.params.delay_ms} ms · ${step.params.feedback} · ${step.params.mix}`
    case 'normalize':
      return `peak ${step.params.target_peak}`
  }
}
