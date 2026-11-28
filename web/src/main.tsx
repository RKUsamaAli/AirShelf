import { render, ComponentChildren } from 'preact'
import { useCallback, useEffect, useState } from 'preact/hooks'
import { useForceUpdate } from './hooks'
import { api, ApiError, Info, MediaItem, onAuthLost, takeLinkToken } from './api'
import { href, navigate, Route, useLocation } from './router'
import { MediaSource, sourceFor } from './source'
import { count, month } from './format'
import './theme'
import { installRemoteNavigation } from './remote'
import { Grid } from './components/Grid'
import { Viewer } from './components/Viewer'
import { Folders, Breadcrumbs } from './components/Folders'
import { Offline } from './components/Offline'
import { PinScreen } from './components/PinScreen'
import { Shell, PageHeader, ThemeSwitch, OfflineBar } from './components/Shell'
import { Mark } from './components/Icon'
import { SelectionBar } from './components/SelectionBar'
import { Splash, TextSkeleton } from './components/Skeleton'
import './styles.css'

type Auth = 'checking' | 'ok' | 'pin' | 'blocked' | 'off' | 'unreachable'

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
      else if (e instanceof ApiError && e.status === 403) setAuth(e.code === 'share_off' ? 'off' : 'blocked')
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
    return onAuthLost((state) => setAuth(state === 'unauthorized' ? 'pin' : state))
  }, [])

  // Recover by itself when the sharing device comes back.
  useEffect(() => {
    if (online && auth === 'unreachable') loadInfo()
  }, [online, auth])

  if (auth === 'checking') return <Splash />
  if (auth === 'pin') return <PinScreen onSuccess={loadInfo} />
  if (auth === 'blocked' || auth === 'off') {
    return (
      <main class="center-screen">
        <div class="notice-card">
          <Mark size={40} />
          <h1>{auth === 'off' ? 'This connection is off' : 'Disconnected'}</h1>
          <p class="muted">
            {auth === 'off'
              ? 'The owner turned this connection off. Ask them to turn it on again, then reload this page.'
              : 'The owner of the sharing device disconnected you. Ask them to stop and start sharing again, then open the new link.'}
          </p>
          <ThemeSwitch />
        </div>
      </main>
    )
  }

  // While the sharing device is unreachable only saved items can work.
  const route: Route = auth === 'unreachable' && loc.route.page !== 'offline' ? { page: 'offline' } : loc.route
  return (
    <>
      {(!online || auth === 'unreachable') && <OfflineBar name={info?.name} />}
      <Shell info={info} online={online && auth !== 'unreachable'} route={route}>
        <Page route={route} view={loc.view} info={info} />
      </Shell>
    </>
  )
}

function Page({ route, view, info }: { route: Route; view: number | null; info: Info | null }) {
  switch (route.page) {
    case 'images':
      return (
        <MediaPage
          title="Photos"
          noun={['photo', 'photos']}
          total={info?.images}
          source={sourceFor('all:image', () => MediaSource.all('image'))}
          route={route}
          view={view}
          empty="There are no photos to show yet."
        />
      )
    case 'videos':
      return (
        <MediaPage
          title="Videos"
          noun={['video', 'videos']}
          total={info?.videos}
          source={sourceFor('all:video', () => MediaSource.all('video'))}
          route={route}
          view={view}
          empty="There are no videos to show yet."
        />
      )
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
  const path = source.path.length ? source.path : source.folder ? [source.folder] : []
  return (
    <MediaPage
      title={source.folder?.name ?? 'Album'}
      noun={['item', 'items']}
      total={source.total ?? undefined}
      crumbs={<Breadcrumbs path={path.slice(0, -1)} />}
      source={source}
      route={route}
      view={view}
      empty="This album is empty."
    />
  )
}

/** True when the open viewer was pushed onto history from a grid (so Back closes it). */
let viewerPushed = false

interface MediaPageProps {
  title: string
  noun: [string, string]
  total?: number
  crumbs?: ComponentChildren
  source: MediaSource
  route: Route
  view: number | null
  empty: string
}

function MediaPage({ title, noun, total, crumbs, source, route, view, empty }: MediaPageProps) {
  const [top, setTop] = useState<MediaItem | undefined>(undefined)
  const [selecting, setSelecting] = useState(false)
  const [selected, setSelected] = useState<Map<string, MediaItem>>(new Map())
  const toggle = (item: MediaItem) =>
    setSelected((prev) => {
      const next = new Map(prev)
      if (next.has(item.id)) next.delete(item.id)
      else next.set(item.id, item)
      return next
    })
  const stopSelecting = () => {
    setSelecting(false)
    setSelected(new Map())
  }
  // A different page starts with nothing selected.
  useEffect(stopSelecting, [source.key])
  const open = (i: number) => {
    viewerPushed = true
    navigate(href(route, i))
  }
  useEffect(() => {
    if (view === null) viewerPushed = false
  }, [view])
  const n = total ?? source.total
  return (
    <>
      <PageHeader
        title={title}
        crumbs={crumbs}
        meta={n !== undefined && n !== null ? `${count(n)} ${n === 1 ? noun[0] : noun[1]}` : <TextSkeleton />}
        aside={
          <>
            {top && !selecting && <span class="date-chip">{month(top.createdAt)}</span>}
            {(n ?? 0) > 0 && (
              <button class={`btn small ${selecting ? 'primary' : ''}`} onClick={() => (selecting ? stopSelecting() : setSelecting(true))} aria-pressed={selecting}>
                {selecting ? 'Done' : 'Select'}
              </button>
            )}
          </>
        }
      />
      <Grid
        key={source.key}
        source={source}
        onOpen={open}
        emptyText={empty}
        onTopItem={setTop}
        selecting={selecting}
        selected={selected}
        onToggle={toggle}
      />
      {selecting && <SelectionBar selected={selected} onClear={() => setSelected(new Map())} onDone={stopSelecting} />}
      {view !== null && (
        <Viewer
          source={source}
          index={view}
          onIndex={(i) => navigate(href(route, i), true)}
          onClose={() => {
            // Go back if we pushed the viewer; if it was opened from a link, just drop ?view.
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

/** Polls /api/ping; false while the sharing device can't be reached. */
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

installRemoteNavigation()
render(<App />, document.getElementById('app')!)
