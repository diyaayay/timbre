/**
 * Input level bar. Scales a full-width bar with `transform` rather than
 * animating `width`, so the browser composites it on the GPU and it stays
 * smooth at the ~12 updates a second the worklet produces. RMS of speech
 * peaks well below 0.3, so the level is boosted to fill the bar on normal
 * talking.
 */
export function Meter({ level, className = 'w-40' }: { level: number; className?: string }) {
  const scale = Math.min(1, level * 3)
  return (
    <div
      role="meter"
      aria-label="input level"
      aria-valuemin={0}
      aria-valuemax={100}
      aria-valuenow={Math.round(scale * 100)}
      className={`h-2 overflow-hidden rounded-full bg-hairline ${className}`}
    >
      <div
        className="h-full w-full origin-left bg-ok transition-transform duration-150 ease-out will-change-transform"
        style={{ transform: `scaleX(${scale})` }}
      />
    </div>
  )
}
