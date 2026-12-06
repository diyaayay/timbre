import App from './App'
import { buttonClass } from './components/Button'
import { Link } from './components/Link'
import { paths, routeFrom, usePath } from './lib/navigate'
import { Agents } from './site/Agents'
import { Docs } from './site/Docs'
import { Home } from './site/Home'
import { SiteLayout } from './site/SiteLayout'

/** The website at /, /agents and /docs; the recorder app everywhere else. */
export default function Root() {
  const route = routeFrom(usePath())
  switch (route.page) {
    case 'home':
      return <Home />
    case 'agents':
      return <Agents />
    case 'docs':
      return <Docs />
    case 'missing':
      return (
        <SiteLayout>
          <section className="mx-auto flex max-w-md flex-col items-center gap-4 px-4 py-24 text-center">
            <h1 className="font-display text-3xl font-semibold">Page not found</h1>
            <p className="text-body">Nothing lives at this address.</p>
            <Link to={paths.home} className={buttonClass('primary')}>
              Back to the start
            </Link>
          </section>
        </SiteLayout>
      )
    default:
      return <App />
  }
}
