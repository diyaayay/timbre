import { useEffect, useRef, useState, type ReactNode } from 'react'
import { formatDuration } from '../lib/format'
import { Icon } from './Icon'
import { Waveform } from './Waveform'

type Props = {
  src: string
  /** Decoded samples for the waveform; a flat bar is shown until they arrive. */
  samples: Float32Array | null
  durationMs: number
  label: string
  /** Extra controls on the right of the transport row. */
  children?: ReactNode
}

/**
 * Waveform with a playhead, click to seek, and a play button. Changing
 * `src` (original to processed, say) keeps the position and keeps playing,
 * so the two can be compared at the same moment in the clip.
 */
export function Player({ src, samples, durationMs, label, children }: Props) {
  const audio = useRef<HTMLAudioElement>(null)
  const [playing, setPlaying] = useState(false)
  const [time, setTime] = useState(0)
  const resume = useRef<{ time: number; playing: boolean } | null>(null)
  const total = durationMs / 1000

  // Carry the position across a source change.
  const first = useRef(true)
  useEffect(() => {
    const el = audio.current
    if (!el) return
    if (first.current) {
      first.current = false
      return
    }
    resume.current = { time: el.currentTime, playing: !el.paused }
    el.load()
  }, [src])

  const onLoaded = () => {
    const el = audio.current
    const saved = resume.current
    if (!el || !saved) return
    resume.current = null
    el.currentTime = Math.min(saved.time, el.duration || saved.time)
    if (saved.playing) void el.play().catch(() => setPlaying(false))
  }

  const toggle = () => {
    const el = audio.current
    if (!el) return
    if (el.paused) void el.play().catch(() => setPlaying(false))
    else el.pause()
  }

  const seek = (fraction: number) => {
    const el = audio.current
    if (!el || total <= 0) return
    el.currentTime = fraction * total
    setTime(el.currentTime)
  }

  const ticks = rulerTicks(total)

  return (
    <div className="rounded-xl border border-hairline bg-canvas-soft p-4 sm:px-6 sm:py-5">
      <audio
        ref={audio}
        src={src}
        preload="metadata"
        onPlay={() => setPlaying(true)}
        onPause={() => setPlaying(false)}
        onEnded={() => setPlaying(false)}
        onTimeUpdate={(e) => setTime(e.currentTarget.currentTime)}
        onLoadedMetadata={onLoaded}
      />
      {samples ? (
        <Waveform
          samples={samples}
          height={96}
          label={label}
          progress={total > 0 ? time / total : 0}
          onSeek={seek}
        />
      ) : (
        <div className="flex h-24 items-center" aria-hidden>
          <div className="h-px w-full bg-hairline" />
        </div>
      )}
      <div className="relative mt-2 h-4 font-mono text-[11px] text-mute" aria-hidden>
        {ticks.map((t) => (
          <span key={t} className="absolute" style={{ left: `${(t / total) * 100}%` }}>
            {formatDuration(t * 1000)}
          </span>
        ))}
      </div>
      <div className="mt-3 flex flex-wrap items-center gap-3.5">
        <button
          onClick={toggle}
          aria-label={playing ? 'Pause' : 'Play'}
          className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-ink text-canvas transition hover:opacity-90 focus-visible:ring-2 focus-visible:ring-link focus-visible:outline-none"
        >
          <Icon name={playing ? 'pause' : 'play'} />
        </button>
        <span className="font-mono text-[13px] tabular-nums text-body">
          {formatDuration(time * 1000)} / {formatDuration(durationMs)}
        </span>
        {children && <div className="ml-auto">{children}</div>}
      </div>
    </div>
  )
}

// Five marks at most, on round seconds, so the ruler stays readable from a
// three second clip to a ten minute one.
function rulerTicks(total: number): number[] {
  if (total <= 0) return []
  const steps = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
  const step = steps.find((s) => total / s <= 5) ?? 1200
  const out: number[] = []
  for (let t = 0; t <= total * 0.95; t += step) out.push(t)
  return out
}
