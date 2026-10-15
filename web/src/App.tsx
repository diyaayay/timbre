import { useCallback, useEffect, useState } from 'react'
import { Recorder } from './components/Recorder'
import { RecordingList } from './components/RecordingList'
import { listRecordings, type Recording } from './lib/api'
import { wasmReady } from './lib/wasm'

export default function App() {
  const [wasmOk, setWasmOk] = useState(false)
  const [apiOk, setApiOk] = useState(false)
  const [recordings, setRecordings] = useState<Recording[]>([])
  const [loading, setLoading] = useState(true)
  const [loadError, setLoadError] = useState<string | null>(null)

  useEffect(() => {
    wasmReady.then(() => setWasmOk(true)).catch(() => setWasmOk(false))
    fetch('/healthz')
      .then((r) => setApiOk(r.ok))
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

  useEffect(() => {
    void refresh()
  }, [refresh])

  return (
    <div className="min-h-screen bg-canvas">
      <header className="sticky top-0 z-10 border-b border-hairline bg-canvas/80 backdrop-blur">
        <div className="mx-auto flex max-w-3xl items-center justify-between px-6 py-3">
          <span className="font-semibold tracking-tight text-ink">timbre</span>
          <div className="flex items-center gap-4">
            <Dot ok={wasmOk} label="WASM" />
            <Dot ok={apiOk} label="API" />
          </div>
        </div>
      </header>

      <main className="mx-auto max-w-3xl space-y-10 px-6 py-10">
        <Recorder onSaved={(r) => setRecordings((list) => [r, ...list])} />

        <section>
          <h2 className="mb-2 text-sm font-medium text-ink">Recordings</h2>
          {loadError && <p className="mb-2 text-sm text-red-500">Could not load recordings: {loadError}</p>}
          <RecordingList
            recordings={recordings}
            loading={loading}
            onDeleted={(id) => setRecordings((list) => list.filter((r) => r.id !== id))}
            onSaved={(r) => setRecordings((list) => [r, ...list])}
          />
        </section>
      </main>
    </div>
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
