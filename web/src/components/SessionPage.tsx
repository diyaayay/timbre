import { useEffect, useRef, useState } from 'react'
import { Presence, Socket, type Channel } from 'phoenix'
import { SAMPLE_RATE, useRecorder } from '../audio/useRecorder'
import { audioUrl, createSession, type Recording } from '../lib/api'
import { wasmReady, type Kit } from '../lib/wasm'
import { formatDuration } from '../lib/format'
import { Button } from './Button'
import { Meter } from './Meter'
import { navigate } from '../lib/navigate'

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
      navigate(`/s/${next.slug}`)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
    }
  }

  const copyLink = async () => {
    await navigator.clipboard.writeText(window.location.href)
    setCopied(true)
    setTimeout(() => setCopied(false), 1500)
  }

  if (phase === 'naming' || phase === 'joining') {
    return (
      <section className="animate-rise rounded-lg border border-hairline p-5">
        <h2 className="mb-1 text-sm font-medium text-ink">Join session</h2>
        <p className="mb-4 text-sm text-mute">
          Everyone who opens this link and joins is recorded together.
        </p>
        <form
          className="flex gap-2"
          onSubmit={(e) => {
            e.preventDefault()
            void join()
          }}
        >
          <input
            value={name}
            onChange={(e) => setName(e.target.value)}
            placeholder="Your name"
            maxLength={40}
            autoFocus
            className="w-full rounded-md border border-hairline bg-canvas px-3 py-2 text-sm text-ink placeholder:text-mute focus:border-link focus:outline-none"
          />
          <Button primary type="submit" disabled={phase === 'joining'}>
            {phase === 'joining' ? 'Joining…' : 'Join'}
          </Button>
        </form>
      </section>
    )
  }

  if (phase === 'error') {
    return (
      <section className="animate-rise rounded-lg border border-hairline p-5">
        <p className="text-sm text-red-500">{error}</p>
        <a
          href="/"
          className="mt-3 inline-block text-sm text-link"
          onClick={(e) => {
            e.preventDefault()
            navigate('/')
          }}
        >
          Back to recordings
        </a>
      </section>
    )
  }

  const streaming = rec.status === 'recording'
  return (
    <section className="animate-rise space-y-5 rounded-lg border border-hairline p-5">
      <div className="flex items-center justify-between">
        <h2 className="text-sm font-medium text-ink">
          Session <span className="font-mono text-mute">{slug}</span>
        </h2>
        <button onClick={copyLink} className="text-xs text-link">
          {copied ? 'Copied' : 'Copy invite link'}
        </button>
      </div>

      <div>
        <div className="mb-1 text-xs text-mute">In the room</div>
        <ul className="flex flex-wrap gap-2">
          {participants.map((p) => (
            <li
              key={p.id}
              className="rounded-full border border-hairline px-3 py-1 text-sm text-ink"
            >
              {p.name}
              {p.id === me && <span className="text-mute"> (you)</span>}
            </li>
          ))}
        </ul>
      </div>

      {phase === 'mixed' && mixed ? (
        <div>
          <div className="mb-1 text-xs text-mute">
            Mixed recording · {formatDuration(mixed.duration_ms)}
          </div>
          <audio controls src={audioUrl(mixed.id)} className="w-full" />
          <p className="mt-2 text-sm text-mute">
            Saved as “{mixed.title}”.{' '}
            <a
              href="/"
              className="text-link"
              onClick={(e) => {
                e.preventDefault()
                navigate('/')
              }}
            >
              See all recordings
            </a>
          </p>
          <div className="mt-3">
            <Button primary onClick={startAnother}>
              Start another session
            </Button>
          </div>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-3">
          <Button
            primary={!streaming}
            onClick={streaming ? () => void rec.stop() : rec.start}
            disabled={rec.status === 'starting'}
          >
            {rec.status === 'starting' ? 'Starting…' : streaming ? 'Stop my mic' : 'Stream my mic'}
          </Button>
          {streaming && (
            <>
              <span className="animate-pulse-dot h-2 w-2 rounded-full bg-red-500" aria-hidden />
              <Meter level={rec.level} />
              <span className="font-mono text-sm tabular-nums text-mute">
                {formatDuration(rec.seconds * 1000)}
              </span>
            </>
          )}
          <Button onClick={finish}>Finish and mix</Button>
        </div>
      )}

      {(error || rec.error) && <p className="text-sm text-red-500">{error ?? rec.error}</p>}
    </section>
  )
}
