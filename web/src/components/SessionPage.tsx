import { useEffect, useRef, useState } from 'react'
import { Presence, Socket, type Channel } from 'phoenix'
import { SAMPLE_RATE, useRecorder } from '../audio/useRecorder'
import { audioUrl, createSession, type Recording } from '../lib/api'
import { wasmReady, type Kit } from '../lib/wasm'
import { formatDuration } from '../lib/format'
import { Button, buttonClass } from './Button'
import { Meter } from './Meter'
import { navigate, paths } from '../lib/navigate'
import { Icon } from './Icon'
import { Link } from './Link'
import { Player } from './Player'

type Phase = 'naming' | 'joining' | 'in' | 'mixed' | 'error'
type Participant = { id: string; name: string }

/**
 * One shared room at /s/<slug>. Join with a name, see who else is here,
 * stream your microphone, and when anyone presses "Finish and mix" the
 * server merges every stream into one recording and tells the room.
 */
export function SessionPage({ slug }: { slug: string }) {
  const [phase, setPhase] = useState<Phase>('naming')
  const [name, setName] = useState('')
  const [participants, setParticipants] = useState<Participant[]>([])
  const [me, setMe] = useState<string | null>(null)
  const [mixed, setMixed] = useState<Recording | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [copied, setCopied] = useState(false)

  const socket = useRef<Socket | null>(null)
  const channel = useRef<Channel | null>(null)
  const kit = useRef<Kit | null>(null)

  // Streaming mode: every ~85 ms batch becomes 16-bit PCM in Rust and goes
  // down the channel as a binary frame. Nothing is kept in the tab.
  const rec = useRecorder({
    onBatch: (samples) => {
      const ch = channel.current
      const k = kit.current
      if (ch && k) ch.push('chunk', k.to_pcm16(samples).buffer)
    },
  })

  // Leaving the page releases the channel and closes the websocket.
  useEffect(() => {
    return () => {
      channel.current?.leave()
      socket.current?.disconnect()
    }
  }, [])

  const join = async () => {
    setPhase('joining')
    setError(null)
    kit.current = await wasmReady
    const sock = new Socket('/socket')
    // The client reconnects by itself; say so rather than giving up.
    sock.onError(() => setError('Connection lost, retrying…'))
    sock.onOpen(() => setError(null))
    sock.connect()
    socket.current = sock
    const ch = sock.channel(`session:${slug}`, { name, sample_rate: SAMPLE_RATE })
    const presence = new Presence(ch)
    presence.onSync(() =>
      setParticipants(presence.list((id, { metas }) => ({ id, name: metas[0].name }))),
    )
    ch.on('mixed', (payload: { data: Recording }) => {
      setMixed(payload.data)
      setPhase('mixed')
      void rec.stop()
    })
    ch.join()
      .receive('ok', (reply: { participant_id: string }) => {
        setMe(reply.participant_id)
        setPhase('in')
      })
      .receive('error', (reply: { reason?: string }) => {
        setError(reply.reason ?? 'could not join')
        setPhase('error')
        sock.disconnect()
      })
      .receive('timeout', () => {
        setError('The server did not answer the join request.')
        setPhase('error')
        sock.disconnect()
      })
    channel.current = ch
  }

  const finish = () => {
    channel.current
      ?.push('finish', {})
      .receive('error', (reply: { reason?: string }) => setError(reply.reason ?? 'could not mix'))
  }

  // A session is one take: a fresh link for the next one, which the others
  // follow. Keeps "one link, one recording" simple on the server.
  const startAnother = async () => {
    try {
      const next = await createSession()
      navigate(paths.session(next.slug))
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }

  const copyLink = async () => {
    try {
      await navigator.clipboard.writeText(window.location.href)
      setCopied(true)
      setTimeout(() => setCopied(false), 1500)
    } catch {
      setError('Could not copy: the browser refused clipboard access.')
    }
  }

  const card =
    'mx-auto flex w-full max-w-2xl flex-col gap-6 rounded-xl border border-hairline bg-canvas-soft px-4 py-5 sm:p-8'

  if (phase === 'naming' || phase === 'joining') {
    return (
      <section className={card}>
        <div>
          <h1 className="font-display text-2xl font-semibold text-ink">Join the session</h1>
          <p className="mt-1.5 text-sm text-body">
            Everyone who joins streams their microphone to the server, which lines the streams up
            and mixes them into one recording.
          </p>
        </div>
        <form
          className="flex flex-col gap-2"
          onSubmit={(e) => {
            e.preventDefault()
            void join()
          }}
        >
          <label htmlFor="session-name" className="text-sm text-ink">
            Your name
          </label>
          <div className="flex flex-wrap gap-2">
            <input
              id="session-name"
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="Your name"
              maxLength={40}
              autoFocus
              className="min-h-11 min-w-0 flex-1 basis-48 rounded-lg border border-hairline-strong bg-canvas px-3 text-sm text-ink placeholder:text-mute focus:border-link focus:outline-none"
            />
            <Button look="accent" type="submit" disabled={phase === 'joining'}>
              {phase === 'joining' ? 'Joining…' : 'Join'}
            </Button>
          </div>
        </form>
      </section>
    )
  }

  if (phase === 'error') {
    return (
      <section className={card}>
        <p className="text-sm text-danger">{error}</p>
        <Link to={paths.app} className={buttonClass('ghost', 'self-start')}>
          Back to recordings
        </Link>
      </section>
    )
  }

  const streaming = rec.status === 'recording'
  return (
    <section className={card}>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="font-display text-2xl font-semibold text-ink">Shared session</h1>
          <p className="mt-1 font-mono text-[13px] text-mute">{slug}</p>
        </div>
        <Button onClick={copyLink}>
          <Icon name={copied ? 'check' : 'copy'} />
          {copied ? 'Copied' : 'Copy invite link'}
        </Button>
      </div>

      <div>
        <p className="mb-2.5 text-[13px] text-mute">In the room</p>
        <ul className="flex flex-wrap gap-2">
          {participants.map((p) => (
            <li
              key={p.id}
              className="inline-flex min-h-9 items-center gap-2 rounded-full border border-hairline-strong px-3.5 text-sm text-ink"
            >
              {p.name}
              {p.id === me && <span className="text-mute">(you)</span>}
            </li>
          ))}
        </ul>
      </div>

      <div className="flex flex-col gap-4 border-t border-hairline pt-6">
        {phase === 'mixed' && mixed ? (
          <>
            <p className="text-[13px] text-mute">
              Mixed recording · {formatDuration(mixed.duration_ms)}
            </p>
            <Player
              src={audioUrl(mixed.id)}
              samples={null}
              durationMs={mixed.duration_ms}
              label="mixed recording"
            />
            <p className="text-sm text-body">Saved as "{mixed.title}".</p>
            <div className="flex flex-wrap gap-2">
              <Link to={paths.recording(mixed.id)} className={buttonClass('primary')}>
                Open the recording
              </Link>
              <Button onClick={startAnother}>Start another session</Button>
            </div>
          </>
        ) : (
          <>
            <div className="flex flex-wrap items-center gap-3.5">
              {streaming && (
                <span className="animate-pulse-dot h-2 w-2 rounded-full bg-record" aria-hidden />
              )}
              <span className="font-mono text-[28px] leading-none text-ink tabular-nums">
                {formatDuration(rec.seconds * 1000)}
              </span>
              <Meter level={streaming ? rec.level : 0} className="min-w-32 flex-1 sm:max-w-xs" />
            </div>
            <div className="flex flex-wrap gap-2">
              <Button
                look={streaming ? 'ghost' : 'record'}
                onClick={streaming ? () => void rec.stop() : rec.start}
                disabled={rec.status === 'starting'}
              >
                {rec.status === 'starting'
                  ? 'Starting…'
                  : streaming
                    ? 'Stop my mic'
                    : 'Stream my mic'}
              </Button>
              <Button primary onClick={finish}>
                Finish and mix
              </Button>
            </div>
            <p className="text-[13px] text-mute">
              Finishing mixes what has arrived into one recording for everyone in the room.
            </p>
          </>
        )}
        {(error || rec.error) && <p className="text-sm text-danger">{error ?? rec.error}</p>}
      </div>
    </section>
  )
}
