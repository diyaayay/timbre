import { useCallback, useEffect, useState } from 'react'
import { Button } from './components/Button'
import { Recorder } from './components/Recorder'
import { RecordingList } from './components/RecordingList'
import { SessionPage } from './components/SessionPage'
import { ThemeToggle } from './components/ThemeToggle'
import { createSession, listRecordings, type Recording } from './lib/api'
import { navigate, sessionSlugFrom, usePath } from './lib/navigate'
import { wasmReady } from './lib/wasm'

export default function App() {
  const sessionSlug = sessionSlugFrom(usePath())
  const [wasmOk, setWasmOk] = useState(false)
  const [apiOk, setApiOk] = useState(false)
  const [canTranscribe, setCanTranscribe] = useState(false)
  const [canSuggest, setCanSuggest] = useState(false)
  const [recordings, setRecordings] = useState<Recording[]>([])
  const [loading, setLoading] = useState(true)
  const [loadError, setLoadError] = useState<string | null>(null)

  useEffect(() => {
    wasmReady.then(() => setWasmOk(true)).catch(() => setWasmOk(false))
    fetch('/healthz')
      .then(async (r) => {
        setApiOk(r.ok)
        const body = (await r.json()) as { transcription?: boolean; assistant?: boolean }
        setCanTranscribe(body.transcription === true)
        setCanSuggest(body.assistant === true)
      })
      .catch(() => setApiOk(false))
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

  const replaceRecording = useCallback(
    (fresh: Recording) => setRecordings((list) => list.map((r) => (r.id === fresh.id ? fresh : r))),
    [],
  )

  // Reload the list whenever the home page is shown, including coming back
  // from a session whose mix is now the newest recording.
  useEffect(() => {
    if (!sessionSlug) void refresh()
  }, [sessionSlug, refresh])

  return (
    <div className="min-h-screen bg-canvas">
      <header className="sticky top-0 z-10 border-b border-hairline bg-canvas/80 backdrop-blur">
        <div className="mx-auto flex max-w-3xl items-center justify-between px-6 py-3">
          <a
            href="/"
            className="font-semibold tracking-tight text-ink"
            onClick={(e) => {
              e.preventDefault()
              navigate('/')
            }}
          >
            timbre
          </a>
          <div className="flex items-center gap-4">
            <Dot ok={wasmOk} label="WASM" />
            <Dot ok={apiOk} label="API" />
            <ThemeToggle />
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-3xl space-y-10 px-6 py-10">
        {sessionSlug ? (
          <SessionPage slug={sessionSlug} />
        ) : (
          <>
            <Recorder onSaved={(r) => setRecordings((list) => [r, ...list])} />
            <StartSession />
          </>
        )}

        {!sessionSlug && (
          <section>
            <h2 className="mb-2 text-sm font-medium text-ink">Recordings</h2>
            {loadError && (
              <p className="mb-2 text-sm text-red-500">Could not load recordings: {loadError}</p>
            )}
            <RecordingList
              recordings={recordings}
              loading={loading}
              onDeleted={(id) => setRecordings((list) => list.filter((r) => r.id !== id))}
              onSaved={(r) => setRecordings((list) => [r, ...list])}
              canTranscribe={canTranscribe}
              canSuggest={canSuggest}
              onUpdated={replaceRecording}
            />
          </section>
        )}
      </main>
    </div>
  )
}

function StartSession() {
  const [error, setError] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const start = async () => {
    setBusy(true)
    try {
      const session = await createSession()
      navigate(`/s/${session.slug}`)
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e))
      setBusy(false)
    }
  }
  return (
    <section className="flex items-center gap-4 rounded-lg border border-hairline p-5">
      <Button onClick={start} disabled={busy}>
        {busy ? 'Creating…' : 'Start a shared session'}
      </Button>
      <span className="text-sm text-mute">
        Share the link; everyone's mic is mixed into one recording.
      </span>
      {error && <span className="text-sm text-red-500">{error}</span>}
    </section>
  )
}

function Dot({ ok, label }: { ok: boolean; label: string }) {
  return (
    <span className="inline-flex items-center gap-1.5 text-xs text-mute">
      <span className={`h-1.5 w-1.5 rounded-full ${ok ? 'bg-link' : 'bg-hairline-strong'}`} />
      {label}
    </span>
  )
}
