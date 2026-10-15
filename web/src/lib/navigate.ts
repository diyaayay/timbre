import { useEffect, useState } from 'react'

/**
 * Two pages do not justify a router. `navigate` pushes a history entry and
 * notifies `usePath`, so moving between the home page and a session is a
 * re-render, not a reload, and the back button works.
 */
export function navigate(to: string) {
  window.history.pushState(null, '', to)
  window.dispatchEvent(new PopStateEvent('popstate'))
}

export function usePath(): string {
  const [path, setPath] = useState(window.location.pathname)
  useEffect(() => {
    const onChange = () => setPath(window.location.pathname)
    window.addEventListener('popstate', onChange)
    return () => window.removeEventListener('popstate', onChange)
  }, [])
  return path
}

export function sessionSlugFrom(path: string): string | null {
  return path.match(/^\/s\/([A-Za-z0-9_-]+)$/)?.[1] ?? null
}
