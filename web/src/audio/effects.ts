import type { EffectStep } from '../lib/api'
import type { Kit } from '../lib/wasm'

export type FilterKind = 'none' | 'lowpass' | 'highpass'

export type EffectSettings = {
  filter: FilterKind
  cutoffHz: number
  echo: boolean
  delayMs: number
  feedback: number
  mix: number
  normalize: boolean
  targetPeak: number
}

export const defaultSettings: EffectSettings = {
  filter: 'none',
  cutoffHz: 1000,
  echo: false,
  delayMs: 250,
  feedback: 0.4,
  mix: 0.5,
  normalize: true,
  targetPeak: 0.95,
}

/**
 * Run the enabled effects over a clip. The order is fixed on purpose:
 * filter first so rumble or hiss is removed before it gets echoed,
 * echo second, normalize last so the output peak is what the slider says
 * regardless of what the other two did to the level.
 */
export function applyEffects(
  kit: Kit,
  samples: Float32Array,
  sampleRate: number,
  s: EffectSettings,
): Float32Array {
  let out = samples
  if (s.filter === 'lowpass') out = kit.lowpass(out, sampleRate, s.cutoffHz)
  if (s.filter === 'highpass') out = kit.highpass(out, sampleRate, s.cutoffHz)
  if (s.echo) out = kit.echo(out, sampleRate, s.delayMs, s.feedback, s.mix)
  if (s.normalize) out = kit.normalize(out, s.targetPeak)
  return out
}

/**
 * Settings for a suggested plan. The plan is the whole answer, so an effect
 * it does not mention is switched off rather than left as it was.
 */
export function settingsFromPlan(steps: EffectStep[]): EffectSettings {
  const s: EffectSettings = { ...defaultSettings, filter: 'none', echo: false, normalize: false }
  for (const step of steps) {
    switch (step.effect) {
      case 'high_pass':
      case 'low_pass':
        s.filter = step.effect === 'high_pass' ? 'highpass' : 'lowpass'
        s.cutoffHz = step.params.cutoff_hz
        break
      case 'echo':
        s.echo = true
        s.delayMs = step.params.delay_ms
        s.feedback = step.params.feedback
        s.mix = step.params.mix
        break
      case 'normalize':
        s.normalize = true
        s.targetPeak = step.params.target_peak
        break
    }
  }
  return s
}

export function enabledEffects(s: EffectSettings): string[] {
  const names: string[] = []
  if (s.filter !== 'none')
    names.push(`${s.filter === 'lowpass' ? 'low-pass' : 'high-pass'} ${s.cutoffHz} Hz`)
  if (s.echo) names.push(`echo ${s.delayMs} ms`)
  if (s.normalize) names.push('normalize')
  return names
}

// Cutoff frequencies are perceived logarithmically: 100 to 200 Hz is the
// same musical step as 5 to 10 kHz. The slider works in that space.
const MIN_HZ = 40
const MAX_HZ = 16_000
export const sliderToHz = (t: number) => Math.round(MIN_HZ * Math.pow(MAX_HZ / MIN_HZ, t))
export const hzToSlider = (hz: number) => Math.log(hz / MIN_HZ) / Math.log(MAX_HZ / MIN_HZ)
