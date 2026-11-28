import { api, MediaItem, MediaKind, MediaPage, Crumb } from './api'

export const PAGE_SIZE = 100

/**
 * A paged list of media (all images, all videos, or one album). Pages are
 * fetched on demand by offset, so the grid can jump anywhere in a 50,000-item
 * library without loading what lies between.
 */
export class MediaSource {
  readonly key: string
  total: number | null = null
  folder: Crumb | null = null
  path: Crumb[] = []

  private pages = new Map<number, MediaItem[]>()
  private pending = new Map<number, Promise<void>>()
  private listeners = new Set<() => void>()
  error: unknown = null
  /** Bumped by retry() so views re-request what they need. */
  attempt = 0

  constructor(
    private fetchPage: (offset: number, limit: number) => Promise<MediaPage>,
    key: string,
  ) {
    this.key = key
  }

  static all(type: MediaKind): MediaSource {
    return new MediaSource((o, l) => api.media(type, o, l), 'all:' + type)
  }

  static album(id: string): MediaSource {
    return new MediaSource((o, l) => api.albumMedia(id, null, o, l), 'album:' + id)
  }

  subscribe(fn: () => void): () => void {
    this.listeners.add(fn)
    return () => this.listeners.delete(fn)
  }

  private emit() {
    this.listeners.forEach((f) => f())
  }

  /** Item at `index`, or undefined if its page isn't loaded yet. */
  get(index: number): MediaItem | undefined {
    return this.pages.get(Math.floor(index / PAGE_SIZE))?.[index % PAGE_SIZE]
  }

  /** Loads the page containing `index` (once). */
  ensure(index: number): Promise<void> {
    const page = Math.floor(index / PAGE_SIZE)
    if (this.pages.has(page)) return Promise.resolve()
    const existing = this.pending.get(page)
    if (existing) return existing
    const p = this.fetchPage(page * PAGE_SIZE, PAGE_SIZE)
      .then((res) => {
        this.pages.set(page, res.items)
        this.total = res.total
        if (res.folder) this.folder = res.folder
        if (res.path) this.path = res.path
        this.error = null
      })
      .catch((e) => {
        this.error = e
      })
      .finally(() => {
        this.pending.delete(page)
        this.emit()
      })
    this.pending.set(page, p)
    return p
  }

  /** Loads every page touching [from, to]. */
  ensureRange(from: number, to: number) {
    const last = this.total === null ? to : Math.min(to, this.total - 1)
    for (let p = Math.floor(Math.max(0, from) / PAGE_SIZE); p <= Math.floor(last / PAGE_SIZE); p++) {
      this.ensure(p * PAGE_SIZE)
    }
  }

  /** Forgets loaded pages after an error so a retry fetches again. */
  retry() {
    this.error = null
    this.attempt++
    this.emit()
  }
}

/** Keeps sources alive across tab switches so scroll and loaded pages survive. */
const cache = new Map<string, MediaSource>()
export function sourceFor(key: string, make: () => MediaSource): MediaSource {
  let s = cache.get(key)
  if (!s) {
    s = make()
    cache.set(key, s)
  }
  return s
}
