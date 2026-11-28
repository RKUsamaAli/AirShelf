import { useEffect, useState } from 'preact/hooks'

// Hash routes, so reloading works without any server-side routing:
//   #/images  #/videos  #/folders  #/folders/<id>  #/album/<id>  #/offline
// An open viewer adds `?view=<index>` so the Back button closes it.

export type Route =
  | { page: 'images' }
  | { page: 'videos' }
  | { page: 'folders'; parent: string | null }
  | { page: 'album'; id: string }
  | { page: 'offline' }

export interface Location {
  route: Route
  view: number | null
}

export function parse(hash: string): Location {
  const raw = hash.replace(/^#/, '')
  const [path, query = ''] = raw.split('?')
  const parts = path.split('/').filter(Boolean).map(decodeURIComponent)
  const params = new URLSearchParams(query)
  const viewRaw = params.get('view')
  const view = viewRaw !== null && /^\d+$/.test(viewRaw) ? Number(viewRaw) : null
  let route: Route
  switch (parts[0]) {
    case 'videos':
      route = { page: 'videos' }
      break
    case 'folders':
      route = { page: 'folders', parent: parts[1] ?? null }
      break
    case 'album':
      route = parts[1] ? { page: 'album', id: parts[1] } : { page: 'folders', parent: null }
      break
    case 'offline':
      route = { page: 'offline' }
      break
    default:
      route = { page: 'images' }
  }
  return { route, view }
}

export function href(route: Route, view: number | null = null): string {
  let path: string
  switch (route.page) {
    case 'folders':
      path = route.parent ? `/folders/${encodeURIComponent(route.parent)}` : '/folders'
      break
    case 'album':
      path = `/album/${encodeURIComponent(route.id)}`
      break
    default:
      path = '/' + route.page
  }
  return '#' + path + (view !== null ? `?view=${view}` : '')
}

export function navigate(to: string, replace = false) {
  if (replace) history.replaceState(null, '', to)
  else history.pushState(null, '', to)
  window.dispatchEvent(new HashChangeEvent('hashchange'))
}

export function useLocation(): Location {
  const [loc, setLoc] = useState(() => parse(location.hash))
  useEffect(() => {
    const on = () => setLoc(parse(location.hash))
    window.addEventListener('hashchange', on)
    window.addEventListener('popstate', on)
    return () => {
      window.removeEventListener('hashchange', on)
      window.removeEventListener('popstate', on)
    }
  }, [])
  return loc
}

export function sameRoute(a: Route, b: Route): boolean {
  return href(a) === href(b)
}
