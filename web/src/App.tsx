import { useCallback, useEffect, useState } from 'react'
import { AppShell } from './components/AppShell'
import { buttonClass } from './components/Button'
import { Link } from './components/Link'
import { armRecorder, Recorder } from './components/Recorder'
import { RecordingView } from './components/RecordingView'
import { SessionPage } from './components/SessionPage'
import { listRecordings, type Recording } from './lib/api'
import { navigate, paths, routeFrom, usePath } from './lib/navigate'

/**
 * The recorder app: everything under /app and /s. Holds the list of
 * recordings, which the sidebar and every screen share.
 */
export default function App() {
  const route = routeFrom(usePath())
  const [status, setStatus] = useState({ transcription: false, suggestions: false })
  const [recordings, setRecordings] = useState<Recording[]>([])
  const [loading, setLoading] = useState(true)
  const [loadError, setLoadError] = useState<string | null>(null)

  useEffect(() => {
    fetch('/healthz')
      .then(async (r) => {
        const body = (await r.json()) as { transcription?: boolean; assistant?: boolean }
        setStatus({ transcription: body.transcription === true, suggestions: body.assistant === true })
      })
      .catch(() => setStatus({ transcription: false, suggestions: false }))
  }, [])

  const refresh = useCallback(async () => {
    try {
      setRecordings(await listRecordings())
      setLoadError(null)
    } catch (e) {
      setLoadError(e instanceof Error ? e.message : String(e))
    } finally {
      setLoading(false)
    }
  }, [])

  // Reload on every move between screens, so a session's mix, or a recording
  // an agent just made over MCP, shows up without a manual refresh.
  const where = route.page === 'recording' ? `recording:${route.id}` : route.page
  useEffect(() => {
    void refresh()
    // A new screen starts at its top; switching tabs within one does not move.
    window.scrollTo(0, 0)
  }, [where, refresh])

  const replace = useCallback(
    (fresh: Recording) => setRecordings((list) => list.map((r) => (r.id === fresh.id ? fresh : r))),
    [],
  )
  const added = (r: Recording) => {
    setRecordings((list) => [r, ...list])
    navigate(paths.recording(r.id))
  }
  const removed = (id: number) => {
    setRecordings((list) => list.filter((r) => r.id !== id))
    navigate(paths.app)
  }

  const selected =
    route.page === 'recording' ? (recordings.find((r) => r.id === route.id) ?? null) : null

  return (
    <AppShell
      recordings={recordings}
      loading={loading}
      loadError={loadError}
      selectedId={selected?.id ?? null}
      // With nothing recorded yet the list is empty, so a phone gets the
      // welcome screen instead.
      showing={route.page === 'app' && recordings.length > 0 ? 'list' : 'content'}
      recordButton={route.page !== 'record'}
      status={status}
    >
      {route.page === 'record' ? (
        <Recorder onSaved={added} />
      ) : route.page === 'session' ? (
        <SessionPage key={route.slug} slug={route.slug} />
      ) : route.page === 'recording' && selected ? (
        <RecordingView
          key={selected.id}
          recording={selected}
          tab={route.tab}
          canTranscribe={status.transcription}
          canSuggest={status.suggestions}
          onSaved={added}
          onDeleted={removed}
          onUpdated={replace}
        />
      ) : route.page === 'recording' ? (
        <Notice
          title={loading ? 'Loading…' : 'That recording is not here'}
          body={loading ? '' : 'It may have been deleted, or the demo server restarted.'}
        />
      ) : loading ? (
        <Notice title="Loading…" body="" />
      ) : recordings.length === 0 ? (
        <Welcome />
      ) : (
        <Notice
          title="Pick a recording"
          body="Choose one from the list to play it, add effects or read its transcript."
        />
      )}
    </AppShell>
  )
}

function Welcome() {
  return (
    <section className="m-auto flex max-w-lg flex-col items-center gap-5 py-12 text-center">
      <h1 className="font-display text-3xl font-semibold tracking-tight text-ink">
        Make your first recording
      </h1>
      <p className="text-body">
        Record from your microphone, then transcribe it or describe the sound you want. An agent
        can do the same over MCP.
      </p>
      <Link to={paths.record} onClick={armRecorder} className={buttonClass('record')}>
        <span className="h-2.5 w-2.5 rounded-full bg-white" aria-hidden />
        Record
      </Link>
      <Link to={paths.docs} className="inline-flex min-h-11 items-center text-sm text-link">
        Connect an agent instead
      </Link>
    </section>
  )
}

function Notice({ title, body }: { title: string; body: string }) {
  return (
    <section className="m-auto flex max-w-md flex-col items-center gap-2 py-12 text-center">
      <h1 className="font-display text-xl font-semibold text-ink">{title}</h1>
      {body && <p className="text-sm text-body">{body}</p>}
    </section>
  )
}
