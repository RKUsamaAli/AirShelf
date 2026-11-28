import { render } from 'preact'
import { useForceUpdate } from './hooks'
import { useCallback, useEffect, useState } from 'preact/hooks'
import { api, ApiError, Info, onAuthLost, takeLinkToken } from './api'
import { href, navigate, Route, useLocation } from './router'
import { MediaSource, sourceFor } from './source'
import { count } from './format'
import { Grid } from './components/Grid'
import { Viewer } from './components/Viewer'
import { Folders, Breadcrumbs } from './components/Folders'
import { Offline } from './components/Offline'
import { PinScreen } from './components/PinScreen'
import { Icon } from './components/Icon'
import './styles.css'

type Auth = 'checking' | 'ok' | 'pin' | 'blocked' | 'unreachable'

function App() {
  const [auth, setAuth] = useState<Auth>('checking')
  const [info, setInfo] = useState<Info | null>(null)
  const online = useConnection(auth === 'ok' || auth === 'unreachable')
  const loc = useLocation()

  const loadInfo = useCallback(async () => {
    try {
      setInfo(await api.info())
      setAuth('ok')
    } catch (e) {
      if (e instanceof ApiError && e.status === 401) setAuth('pin')
      else if (e instanceof ApiError && e.status === 403) setAuth('blocked')
      else setAuth('unreachable')
    }
  }, [])

  useEffect(() => {
    const token = takeLinkToken()
    ;(async () => {
      if (token) {
        try {
          await api.auth({ token })
        } catch {
          /* fall through to PIN */
        }
      }
      await loadInfo()
    })()
    return onAuthLost((state) => setAuth(state === 'blocked' ? 'blocked' : 'pin'))
  }, [])

  // Recover automatically when the phone comes back.
  useEffect(() => {
    if (online && auth === 'unreachable') loadInfo()
  }, [online, auth])

  if (auth === 'checking') return <div class="grid-status full"><div class="spinner" /></div>
  if (auth === 'pin') return <PinScreen onSuccess={loadInfo} />
  if (auth === 'blocked') {
    return (
      <main class="pin">
        <div class="pin-card">
          <h1>Disconnected</h1>
          <p class="muted">The phone's owner disconnected this device. Ask them to start sharing again.</p>
        </div>
      </main>
    )
  }

  // While unreachable, only the Offline tab can work.
  const route: Route = auth === 'unreachable' && loc.route.page !== 'offline' ? { page: 'offline' } : loc.route
  return (
    <>
      <Header info={info} route={route} />
      {!online && (
        <div class="banner" role="alert">
          <Icon name="wifi" size={18} />
          <span>
            Can't reach the phone. Make sure AirShelf is open on it and you're on its Wi-Fi. Saved items still work in
            Offline.
          </span>
        </div>
      )}
      <main class="content">
        <Page route={route} view={loc.view} />
      </main>
    </>
  )
}

function Header({ info, route }: { info: Info | null; route: Route }) {
  const tabs: { route: Route; label: string; n?: number }[] = [
    { route: { page: 'images' }, label: 'Images', n: info?.images },
    { route: { page: 'videos' }, label: 'Videos', n: info?.videos },
    { route: { page: 'folders', parent: null }, label: 'Albums' },
    { route: { page: 'offline' }, label: 'Offline' },
  ]
  const active = (r: Route) => r.page === route.page || (r.page === 'folders' && route.page === 'album')
  return (
    <header class="top">
      <div class="brand">
        <svg viewBox="0 0 64 64" width="26" height="26" aria-hidden="true">
          <rect width="64" height="64" rx="14" fill="var(--accent)" />
          <path d="M14 44h36M18 36h28M22 28h20" stroke="#fff" stroke-width="5" stroke-linecap="round" />
        </svg>
        <span>{info?.name ?? 'AirShelf'}</span>
      </div>
      <nav class="tabs" aria-label="Sections">
        {tabs.map((t) => (
          <a key={t.label} href={href(t.route)} class={active(t.route) ? 'active' : ''} aria-current={active(t.route) ? 'page' : undefined}>
            {t.label}
            {t.n !== undefined && <span class="count">{count(t.n)}</span>}
          </a>
        ))}
      </nav>
    </header>
  )
}

function Page({ route, view }: { route: Route; view: number | null }) {
  switch (route.page) {
    case 'images':
      return <MediaPage source={sourceFor('all:image', () => MediaSource.all('image'))} route={route} view={view} empty="No photos on the phone yet." />
    case 'videos':
      return <MediaPage source={sourceFor('all:video', () => MediaSource.all('video'))} route={route} view={view} empty="No videos on the phone yet." />
    case 'album':
      return <AlbumPage id={route.id} route={route} view={view} />
    case 'folders':
      return <Folders parent={route.parent} />
    case 'offline':
      return <Offline />
  }
}

function AlbumPage({ id, route, view }: { id: string; route: Route; view: number | null }) {
  const source = sourceFor('album:' + id, () => MediaSource.album(id))
  const rerender = useForceUpdate()
  useEffect(() => source.subscribe(rerender), [source])
  return (
    <>
      <Breadcrumbs path={source.path.length ? source.path : source.folder ? [source.folder] : []} album />
      <MediaPage source={source} route={route} view={view} empty="This album is empty." />
    </>
  )
}

/** True when the open viewer was pushed onto history from a grid (so Back closes it). */
let viewerPushed = false

function MediaPage({ source, route, view, empty }: { source: MediaSource; route: Route; view: number | null; empty: string }) {
  const open = (i: number) => {
    viewerPushed = true
    navigate(href(route, i))
  }
  useEffect(() => {
    if (view === null) viewerPushed = false
  }, [view])
  return (
    <>
      <Grid key={source.key} source={source} onOpen={open} emptyText={empty} />
      {view !== null && (
        <Viewer
          source={source}
          index={view}
          onIndex={(i) => navigate(href(route, i), true)}
          onClose={() => {
            // Go back if we pushed the viewer, otherwise (opened from a link) just drop ?view.
            if (viewerPushed) {
              viewerPushed = false
              history.back()
            } else navigate(href(route), true)
          }}
        />
      )}
    </>
  )
}

/** Polls /api/ping; false while the phone can't be reached. */
function useConnection(enabled: boolean): boolean {
  const [online, setOnline] = useState(true)
  useEffect(() => {
    if (!enabled) return
    let live = true
    let failures = 0
    let timer: ReturnType<typeof setTimeout>
    const tick = async () => {
      try {
        await api.ping()
        failures = 0
        if (live) setOnline(true)
      } catch {
        failures++
        if (live && failures >= 2) setOnline(false)
      }
      if (live) timer = setTimeout(tick, failures ? 2500 : 5000)
    }
    tick()
    const onOffline = () => setOnline(false)
    const onOnline = () => tick()
    window.addEventListener('offline', onOffline)
    window.addEventListener('online', onOnline)
    return () => {
      live = false
      clearTimeout(timer)
      window.removeEventListener('offline', onOffline)
      window.removeEventListener('online', onOnline)
    }
  }, [enabled])
  return online
}

render(<App />, document.getElementById('app')!)
