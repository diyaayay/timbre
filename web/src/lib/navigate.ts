import { useEffect, useState } from 'react'

/**
 * A handful of pages do not justify a router. `navigate` pushes a history entry and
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

export type Route =
  | { page: 'home' }
  | { page: 'agents' }
  | { page: 'docs' }
  | { page: 'app' }
  | { page: 'record' }
  | { page: 'recording'; id: number; tab: 'effects' | 'transcript' }
  | { page: 'session'; slug: string }
  | { page: 'missing' }

export const paths = {
  home: '/',
  agents: '/agents',
  docs: '/docs',
  app: '/app',
  record: '/app/new',
  recording: (id: number, tab: 'effects' | 'transcript' = 'effects') =>
    tab === 'effects' ? `/app/r/${id}` : `/app/r/${id}/transcript`,
  session: (slug: string) => `/s/${slug}`,
}

export function routeFrom(path: string): Route {
  const clean = path.length > 1 ? path.replace(/\/+$/, '') : path
  if (clean === '/') return { page: 'home' }
  if (clean === '/agents') return { page: 'agents' }
  if (clean === '/docs') return { page: 'docs' }
  if (clean === '/app') return { page: 'app' }
  if (clean === '/app/new') return { page: 'record' }
  const rec = clean.match(/^\/app\/r\/(\d{1,15})(\/transcript)?$/)
  if (rec) return { page: 'recording', id: Number(rec[1]), tab: rec[2] ? 'transcript' : 'effects' }
  const session = clean.match(/^\/s\/([A-Za-z0-9_-]+)$/)
  if (session) return { page: 'session', slug: session[1] }
  return { page: 'missing' }
}
