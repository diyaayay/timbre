import { useState, type FormEvent } from 'react'
import { enabledEffects, settingsFromPlan, type EffectSettings } from '../audio/effects'
import { rateSuggestion, suggestEffects, type EffectPlan, type Rating } from '../lib/api'
import { Button } from './Button'

type Props = {
  recordingId: number
  disabled: boolean
  onSettings: (settings: EffectSettings) => void
}

/**
 * Describe a sound in words and get effect settings back. The server asks a
 * model which effects to use; the answer only moves the controls below, so
 * the person still sees every value, can change it, and presses Apply.
 */
export function EffectAssistant({ recordingId, disabled, onSettings }: Props) {
  const [instruction, setInstruction] = useState('')
  const [busy, setBusy] = useState(false)
  const [plan, setPlan] = useState<EffectPlan | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [rating, setRating] = useState<Rating | null>(null)

  const submit = async (e: FormEvent) => {
    e.preventDefault()
    if (!instruction.trim() || busy) return
    setBusy(true)
    setError(null)
    setPlan(null)
    setRating(null)
    try {
      const fresh = await suggestEffects(recordingId, instruction)
      setPlan(fresh)
      // An answer with no steps is the model declining; leave the controls alone.
      if (fresh.steps.length > 0) onSettings(settingsFromPlan(fresh.steps))
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err))
    } finally {
      setBusy(false)
    }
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
    <div className="mb-4 border-b border-hairline pb-4">
      <form onSubmit={submit} className="flex items-center gap-2">
        <input
          type="text"
          value={instruction}
          onChange={(e) => setInstruction(e.target.value)}
          maxLength={500}
          placeholder="Describe the sound: cut the hiss and add a light echo"
          aria-label="Describe the sound you want"
          className="w-full rounded-md border border-hairline bg-canvas px-3 py-2 text-sm text-ink placeholder:text-mute"
        />
        <Button type="submit" disabled={disabled || busy || !instruction.trim()}>
          {busy ? 'Thinking…' : 'Suggest'}
        </Button>
      </form>

      <div aria-live="polite" className="mt-2 space-y-1 text-xs">
        {error && <p className="text-red-500">{error}</p>}
        {plan && plan.steps.length > 0 && (
          <p className="text-mute">
            Set {enabledEffects(settingsFromPlan(plan.steps)).join(', ')}. Adjust if you like, then
            press Apply.
          </p>
        )}
        {plan && plan.steps.length === 0 && !plan.note && (
          <p className="text-mute">No effect was suggested for that.</p>
        )}
        {plan?.note && <p className="text-mute">{plan.note}</p>}
        {plan?.skipped.map((s, i) => (
          <p key={i} className="text-mute">
            Left out {s.effect}: {s.reason}.
          </p>
        ))}
        {plan && (
          <div className="flex items-center gap-3 pt-1 text-mute">
            <span>
              {plan.usage.turns} model {plan.usage.turns === 1 ? 'turn' : 'turns'},{' '}
              {(plan.usage.prompt_tokens + plan.usage.completion_tokens).toLocaleString()} tokens,{' '}
              {(plan.usage.duration_ms / 1000).toFixed(1)} s
            </span>
            {plan.id !== null && (
              <span className="flex items-center gap-1">
                {(['up', 'down'] as const).map((value) => (
                  <button
                    key={value}
                    type="button"
                    aria-pressed={rating === value}
                    onClick={() => rate(plan.id!, value)}
                    className={`rounded border px-2 py-0.5 ${
                      rating === value ? 'border-ink text-ink' : 'border-hairline hover:text-ink'
                    }`}
                  >
                    {value === 'up' ? 'Helpful' : 'Not helpful'}
                  </button>
                ))}
              </span>
            )}
          </div>
        )}
      </div>
    </div>
  )
}
