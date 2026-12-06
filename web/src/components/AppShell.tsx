import { useState, type ReactNode } from 'react'
import { createSession, type Recording } from '../lib/api'
import { navigate, paths } from '../lib/navigate'
import { buttonClass } from './Button'
import { Icon } from './Icon'
import { Link } from './Link'
import { Logo } from './Logo'
import { armRecorder } from './Recorder'
import { RecordingList } from './RecordingList'
import { ThemeToggle } from './ThemeToggle'

type Props = {
  recordings: Recording[]
  loading: boolean
  loadError: string | null
  selectedId: number | null
  /** On a phone the list and the content are separate screens. */
  showing: 'list' | 'content'
  /** Hidden while the recorder is on screen, which has its own controls. */
  recordButton: boolean
  status: { transcription: boolean; suggestions: boolean }
  children: ReactNode
}

/** Top bar, the recordings on the left, and the current screen on the right. */
export function AppShell({
  recordings,
  loading,
  loadError,
  selectedId,
  showing,
  recordButton,
  status,
  children,
}: Props) {
  const [sessionError, setSessionError] = useState<string | null>(null)
  const [creating, setCreating] = useState(false)

  const startSession = async () => {
    setCreating(true)
    setSessionError(null)
    try {
      navigate(paths.session((await createSession()).slug))
    } catch (e) {
      setSessionError(e instanceof Error ? e.message : String(e))
    } finally {
      setCreating(false)
    }
  }

  const sessionButton = (extra: string) => (
    <button onClick={startSession} disabled={creating} className={buttonClass('ghost', extra)}>
      <Icon name="users" />
      {creating ? 'Creating…' : 'Shared session'}
    </button>
  )

  return (
    <div className="flex min-h-dvh flex-col bg-canvas">
      {/* 61px tall; the sidebar sticks just below it. */}
      <header className="sticky top-0 z-10 flex min-h-[61px] flex-wrap items-center justify-between gap-3 border-b border-hairline bg-chrome px-4 py-2 sm:px-5">
        <Logo to={paths.home} />
        <div className="flex flex-wrap items-center gap-2">
          <Link to={paths.docs} className={buttonClass('quiet', 'px-3 max-md:hidden')}>
            <Icon name="plug" />
            Connect an agent
          </Link>
          {sessionButton('max-md:hidden')}
          {recordButton && (
            <Link to={paths.record} onClick={armRecorder} className={buttonClass('record')}>
              <span className="h-2.5 w-2.5 rounded-full bg-white" aria-hidden />
              Record
            </Link>
          )}
        </div>
      </header>

      <div className="flex flex-1 flex-col md:flex-row">
        <aside
          className={`w-full shrink-0 flex-col gap-1 border-hairline bg-chrome px-3 py-4 md:sticky md:top-[61px] md:flex md:h-[calc(100dvh-61px)] md:w-80 md:overflow-y-auto md:border-r ${
            showing === 'list' ? 'flex flex-1 md:flex-none' : 'hidden'
          }`}
        >
          <RecordingList
            recordings={recordings}
            loading={loading}
            error={loadError}
            selectedId={selectedId}
          />
          {sessionButton('mt-3 md:hidden')}
          {sessionError && <p className="px-2 pt-2 text-sm text-danger">{sessionError}</p>}
          <div className="mt-auto flex items-end justify-between gap-3 border-t border-hairline px-2 pt-3.5">
            <div className="flex flex-col gap-1.5 text-xs text-mute">
              <Status ok={status.transcription} label="Transcription" />
              <Status ok={status.suggestions} label="Effect suggestions" />
            </div>
            <ThemeToggle />
          </div>
        </aside>

        <main
          className={`min-w-0 flex-1 flex-col gap-6 px-4 pt-3 pb-10 md:flex md:px-8 md:pt-7 md:pb-12 ${
            showing === 'content' ? 'flex' : 'hidden'
          }`}
        >
          <Link
            to={paths.app}
            className="inline-flex min-h-11 items-center gap-1 self-start text-sm text-body md:hidden"
          >
            <Icon name="back" />
            Recordings
          </Link>
          {children}
        </main>
      </div>
    </div>
  )
}

function Status({ ok, label }: { ok: boolean; label: string }) {
  return (
    <span className="inline-flex items-center gap-2">
      <span className={`h-[7px] w-[7px] rounded-full ${ok ? 'bg-ok' : 'bg-hairline-strong'}`} />
      {label} {ok ? 'ready' : 'off'}
    </span>
  )
}
