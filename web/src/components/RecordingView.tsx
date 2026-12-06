import { useEffect, useState } from 'react'
import { audioUrl, deleteRecording, type Recording } from '../lib/api'
import { formatBytes, formatDate, formatDuration } from '../lib/format'
import { paths } from '../lib/navigate'
import { useClip } from '../lib/useClip'
import { Button, buttonClass } from './Button'
import { EffectsPanel, type Processed } from './EffectsPanel'
import { Icon } from './Icon'
import { Link } from './Link'
import { Player } from './Player'
import { Transcription } from './Transcription'

type Props = {
  recording: Recording
  tab: 'effects' | 'transcript'
  canTranscribe: boolean
  canSuggest: boolean
  onSaved: (recording: Recording) => void
  onDeleted: (id: number) => void
  onUpdated: (recording: Recording) => void
}

/** One recording: its details, a player, and the effects and transcript tabs. */
export function RecordingView({
  recording,
  tab,
  canTranscribe,
  canSuggest,
  onSaved,
  onDeleted,
  onUpdated,
}: Props) {
  const { clip, error: clipError } = useClip(recording.id)
  const [processed, setProcessed] = useState<Processed | null>(null)
  const [version, setVersion] = useState<'original' | 'effects'>('original')
  const [confirming, setConfirming] = useState(false)
  const [error, setError] = useState<string | null>(null)

  // Nothing to compare against once the effects are all off.
  useEffect(() => {
    if (!processed) setVersion('original')
  }, [processed])

  const remove = async () => {
    setError(null)
    try {
      await deleteRecording(recording.id)
      onDeleted(recording.id)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setConfirming(false)
    }
  }

  const withEffects = version === 'effects' && processed !== null
  const chip =
    'inline-flex h-6 items-center rounded-full border border-hairline bg-canvas-soft px-2.5 font-mono text-[11px] text-body'

  return (
    <>
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-2.5">
          <h1 className="font-display text-2xl font-semibold tracking-tight break-words text-ink sm:text-3xl">
            {recording.title}
          </h1>
          <div className="flex flex-wrap gap-1.5">
            <span className={chip}>{formatDuration(recording.duration_ms)}</span>
            <span className={chip}>{formatBytes(recording.byte_size)}</span>
            <span className={chip}>{recording.sample_rate / 1000} kHz mono WAV</span>
            <span className={chip}>{formatDate(recording.inserted_at)}</span>
          </div>
        </div>
        <div className="flex gap-2">
          {confirming ? (
            <>
              {/* Keep sits where the trash button was, so a double click cannot delete. */}
              <Button look="record" onClick={remove}>
                Delete
              </Button>
              <Button onClick={() => setConfirming(false)}>Keep</Button>
            </>
          ) : (
            <>
              <a href={audioUrl(recording.id)} download className={buttonClass('ghost')}>
                <Icon name="download" />
                Download
              </a>
              <Button
                onClick={() => setConfirming(true)}
                aria-label={`Delete ${recording.title}`}
                className="w-11 px-0 text-danger"
              >
                <Icon name="trash" />
              </Button>
            </>
          )}
        </div>
      </div>

      {(error || clipError) && <p className="text-sm text-danger">{error ?? clipError}</p>}

      <Player
        src={withEffects ? processed.url : audioUrl(recording.id)}
        samples={withEffects ? processed.samples : (clip?.samples ?? null)}
        durationMs={recording.duration_ms}
        label={withEffects ? 'waveform with effects' : 'waveform of the recording'}
      >
        {(tab === 'effects' || processed) && (
          <div
            role="group"
            aria-label="Which version to play"
            className="flex rounded-[10px] border border-hairline bg-canvas p-[3px]"
          >
            {(['original', 'effects'] as const).map((v) => (
              <button
                key={v}
                aria-pressed={version === v}
                disabled={v === 'effects' && !processed}
                onClick={() => setVersion(v)}
                className={`min-h-[38px] rounded-[7px] px-3.5 text-sm font-medium transition disabled:opacity-40 ${
                  version === v ? 'bg-hairline text-ink' : 'text-body hover:text-ink'
                }`}
              >
                {v === 'original' ? 'Original' : 'With effects'}
              </button>
            ))}
          </div>
        )}
      </Player>

      <nav className="flex gap-1 border-b border-hairline" aria-label="Recording sections">
        {(['effects', 'transcript'] as const).map((t) => (
          <Link
            key={t}
            to={paths.recording(recording.id, t)}
            aria-current={tab === t ? 'page' : undefined}
            className={`-mb-px inline-flex min-h-11 items-center border-b-2 px-3.5 text-sm font-medium ${
              tab === t ? 'border-link text-ink' : 'border-transparent text-body hover:text-ink'
            }`}
          >
            {t === 'effects' ? 'Effects' : 'Transcript'}
          </Link>
        ))}
      </nav>

      {/* Both panels stay mounted: the effect settings survive a look at the
          transcript, and a transcription in progress keeps being polled. */}
      <div hidden={tab !== 'effects'}>
        <EffectsPanel
          recording={recording}
          clip={clip}
          canSuggest={canSuggest}
          onSaved={onSaved}
          onProcessed={setProcessed}
        />
      </div>
      <div hidden={tab !== 'transcript'}>
        <Transcription recording={recording} enabled={canTranscribe} onUpdated={onUpdated} />
      </div>
    </>
  )
}
