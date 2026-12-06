import { useEffect, useRef } from 'react'

type Props = {
  samples: Float32Array
  height?: number
  label?: string
  /** Fraction already played, 0 to 1. Columns before it are drawn in the accent. */
  progress?: number
  /** Called with a fraction when the waveform is clicked. */
  onSeek?: (fraction: number) => void
}

/**
 * Peak waveform on a canvas. One column per CSS pixel, each drawn from the
 * min and max of the samples it covers, which is how every audio editor does
 * it: cheap, and it shows clipping, silence and level at a glance. The
 * canvas is scaled for the device pixel ratio so it stays sharp on high-DPI
 * screens. Colours come from the theme tokens so it follows light and dark.
 */
export function Waveform({ samples, height = 56, label, progress, onSeek }: Props) {
  const canvas = useRef<HTMLCanvasElement>(null)

  useEffect(() => {
    const el = canvas.current
    if (!el) return
    const ctx = el.getContext('2d')
    if (!ctx) return

    const draw = () => {
      const width = el.clientWidth
      if (width === 0) return // not laid out yet; the observer will call again
      const dpr = window.devicePixelRatio || 1
      el.width = Math.floor(width * dpr)
      el.height = Math.floor(height * dpr)
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0)

      const styles = getComputedStyle(el)
      const stroke = styles.getPropertyValue('--color-link').trim() || '#0070f3'
      const axis = styles.getPropertyValue('--color-hairline').trim() || '#ebebeb'
      const rest = styles.getPropertyValue('--color-hairline-strong').trim() || '#a1a1a1'
      // Without a playhead the whole clip is drawn in the accent.
      const played = progress === undefined ? width : progress * width

      ctx.clearRect(0, 0, width, height)
      ctx.fillStyle = axis
      ctx.fillRect(0, height / 2, width, 1)

      const columns = Math.max(1, Math.floor(width))
      const per = samples.length / columns
      const mid = height / 2
      for (let x = 0; x < columns; x++) {
        ctx.fillStyle = x < played ? stroke : rest
        const start = Math.floor(x * per)
        const end = Math.min(samples.length, Math.floor((x + 1) * per) || start + 1)
        let min = 0
        let max = 0
        for (let i = start; i < end; i++) {
          const s = samples[i]
          if (s < min) min = s
          if (s > max) max = s
        }
        // At least one pixel so silence still reads as a line.
        const top = mid - max * mid
        const bottom = mid - min * mid
        ctx.fillRect(x, top, 1, Math.max(1, bottom - top))
      }
    }

    draw()
    // Redraw when the box changes (first layout, window resize) and when the
    // theme flips, since the colours are read from the theme at draw time.
    const resize = new ResizeObserver(draw)
    resize.observe(el)
    const theme = new MutationObserver(draw)
    theme.observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] })
    return () => {
      resize.disconnect()
      theme.disconnect()
    }
  }, [samples, height, progress])

  return (
    <canvas
      ref={canvas}
      role="img"
      aria-label={label ?? 'waveform'}
      className={`block w-full rounded-md ${onSeek ? 'cursor-pointer' : ''}`}
      style={{ height }}
      onClick={
        onSeek &&
        ((e) => {
          const box = e.currentTarget.getBoundingClientRect()
          onSeek(Math.min(1, Math.max(0, (e.clientX - box.left) / box.width)))
        })
      }
    />
  )
}
