// Client for the Gallerybeam HTTP API. Keep in sync with docs/API.md.

export type MediaKind = 'image' | 'video'

export interface MediaItem {
  id: string
  type: MediaKind
  width: number
  height: number
  duration: number | null
  size: number | null
  createdAt: number
  mime: string
  version: string
  name: string | null
}

export interface Crumb {
  id: string
  name: string
}

export interface MediaPage {
  items: MediaItem[]
  nextCursor: string | null
  total: number
  folder?: Crumb
  path?: Crumb[]
}

export interface FolderEntry {
  id: string
  name: string
  kind: 'folder' | 'album'
  count: number
  coverId: string | null
  coverVersion: string | null
}

export interface FolderListing {
  folders: FolderEntry[]
  path: Crumb[]
}

export interface Info {
  name: string
  platform: string
  appVersion: string
  images: number
  videos: number
  idleTimeoutMinutes: number
  /** The connection this browser is signed in to. */
  shareName?: string
  /** "selection" when the connection shares only some items (no albums). */
  scope?: 'all' | 'selection'
}

export interface VideoPreparation {
  ready: boolean
  progress: number
  converted: boolean
}

export class ApiError extends Error {
  constructor(
    public status: number,
    public code: string,
    public body: Record<string, unknown> = {},
  ) {
    super(`${status} ${code}`)
  }
}

type AuthListener = (state: 'unauthorized' | 'blocked' | 'off') => void
const authListeners = new Set<AuthListener>()

/** Called when any request finds the session gone (401) or the device kicked (403). */
export function onAuthLost(fn: AuthListener): () => void {
  authListeners.add(fn)
  return () => authListeners.delete(fn)
}

async function request<T>(path: string, init: RequestInit = {}, timeoutMs = 20000): Promise<T> {
  const ctrl = new AbortController()
  const timer = setTimeout(() => ctrl.abort(), timeoutMs)
  let res: Response
  try {
    res = await fetch(path, { credentials: 'same-origin', cache: 'no-store', ...init, signal: init.signal ?? ctrl.signal })
  } finally {
    clearTimeout(timer)
  }
  let body: Record<string, unknown> = {}
  const text = await res.text()
  if (text) {
    try {
      body = JSON.parse(text)
    } catch {
      body = {}
    }
  }
  if (!res.ok) {
    const code = typeof body.error === 'string' ? body.error : 'http_' + res.status
    if (res.status === 401 && code === 'unauthorized') authListeners.forEach((f) => f('unauthorized'))
    if (res.status === 403 && code === 'blocked') authListeners.forEach((f) => f('blocked'))
    if (res.status === 403 && code === 'share_off') authListeners.forEach((f) => f('off'))
    throw new ApiError(res.status, code, body)
  }
  return body as T
}

const enc = encodeURIComponent

export const api = {
  ping: () => request<{ ok: boolean }>('/api/ping', {}, 4000),

  /** Exchanges the link token or a PIN for a session cookie. */
  auth: (cred: { pin: string } | { token: string }) =>
    request<{ ok: boolean }>('/api/auth', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(cred),
    }),

  info: () => request<Info>('/api/info'),

  media: (type: MediaKind | null, offset: number, limit = 100) =>
    request<MediaPage>(`/api/media?${type ? `type=${type}&` : ''}cursor=${offset}&limit=${limit}`),

  folders: (parent: string | null) => request<FolderListing>(`/api/folders?parent=${enc(parent ?? '')}`),

  albumMedia: (id: string, type: MediaKind | null, offset: number, limit = 100) =>
    request<MediaPage>(`/api/folders/${enc(id)}/media?${type ? `type=${type}&` : ''}cursor=${offset}&limit=${limit}`),

  prepareVideo: (id: string, compat: boolean) =>
    request<VideoPreparation>(`/api/video/${enc(id)}/prepare?compat=${compat ? 1 : 0}`, { method: 'POST' }, 60000),
}

export const urls = {
  thumb: (id: string, version: string | null, size = 300) => `/thumb/${enc(id)}?v=${enc(version ?? '0')}&size=${size}`,
  image: (item: MediaItem) => `/image/${enc(item.id)}?v=${enc(item.version)}`,
  /** A version sized for this screen: quick, and on the device even when the original is in the cloud. */
  display: (item: MediaItem) => `/image/${enc(item.id)}?v=${enc(item.version)}&max=${displayMax()}`,
  video: (item: MediaItem, compat: boolean) => `/video/${enc(item.id)}?v=${enc(item.version)}&compat=${compat ? 1 : 0}`,
  download: (item: MediaItem) => `/download/${enc(item.id)}`,
}

/** Long side of the screen in device pixels, in the sizes the server makes. */
export function displayMax(): number {
  const px = Math.max(screen.width, screen.height) * (window.devicePixelRatio || 1)
  return px <= 1280 ? 1280 : px <= 2048 ? 2048 : 2560
}

/** True when this browser can decode HEVC in MP4 (Safari, some Edge/Chrome builds with hardware support). */
export function canPlayHEVC(): boolean {
  try {
    const v = document.createElement('video')
    return v.canPlayType('video/mp4; codecs="hvc1"') !== '' || v.canPlayType('video/mp4; codecs="hev1"') !== ''
  } catch {
    return false
  }
}

/** Takes `?t=` from the address bar, if present, and removes it so it isn't bookmarked or shared. */
export function takeLinkToken(): string | null {
  const url = new URL(location.href)
  const t = url.searchParams.get('t')
  if (t) {
    url.searchParams.delete('t')
    history.replaceState(history.state, '', url.pathname + (url.search || '') + url.hash)
  }
  return t
}
