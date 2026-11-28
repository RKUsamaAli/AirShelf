// "Save for offline": stores files in IndexedDB so they keep working after
// the sharing device disconnects.
//
// The sharing device serves plain http:// on a local address, which browsers do not
// treat as a secure context, so the Cache API, OPFS and service workers are
// unavailable. IndexedDB works everywhere. Files are stored in 4 MB chunks so
// a 1 GB video never has to sit in memory at once; playback joins the chunks
// into one Blob, which browsers keep on disk.

export interface SavedItem {
  id: string
  type: 'image' | 'video'
  name: string
  mime: string
  size: number
  savedAt: number
  chunks: number
  complete: boolean
  thumb?: Blob
}

const DB_NAME = 'gallerybeam'
const DB_VERSION = 1
const CHUNK = 4 * 1024 * 1024

let dbPromise: Promise<IDBDatabase> | null = null

function db(): Promise<IDBDatabase> {
  if (!dbPromise) {
    dbPromise = new Promise((resolve, reject) => {
      if (typeof indexedDB === 'undefined') return reject(new Error('Offline storage is not available in this browser.'))
      const req = indexedDB.open(DB_NAME, DB_VERSION)
      req.onupgradeneeded = () => {
        const d = req.result
        if (!d.objectStoreNames.contains('items')) d.createObjectStore('items', { keyPath: 'id' })
        if (!d.objectStoreNames.contains('chunks')) d.createObjectStore('chunks')
      }
      req.onsuccess = () => resolve(req.result)
      req.onerror = () => reject(req.error)
    })
    dbPromise.catch(() => (dbPromise = null))
  }
  return dbPromise
}

function tx<T>(stores: string[], mode: IDBTransactionMode, fn: (t: IDBTransaction) => IDBRequest<T> | void): Promise<T> {
  return db().then(
    (d) =>
      new Promise<T>((resolve, reject) => {
        const t = d.transaction(stores, mode)
        let result: T
        const req = fn(t)
        if (req) req.onsuccess = () => (result = req.result)
        t.oncomplete = () => resolve(result)
        t.onerror = () => reject(t.error)
        t.onabort = () => reject(t.error ?? new Error('Storage transaction aborted'))
      }),
  )
}

const listeners = new Set<() => void>()
export function onOfflineChange(fn: () => void): () => void {
  listeners.add(fn)
  return () => listeners.delete(fn)
}
const changed = () => listeners.forEach((f) => f())

export async function listSaved(): Promise<SavedItem[]> {
  const all = await tx<SavedItem[]>(['items'], 'readonly', (t) => t.objectStore('items').getAll())
  return (all ?? []).filter((i) => i.complete).sort((a, b) => b.savedAt - a.savedAt)
}

export async function isSaved(id: string): Promise<boolean> {
  const item = await tx<SavedItem | undefined>(['items'], 'readonly', (t) => t.objectStore('items').get(id))
  return !!item?.complete
}

export async function removeSaved(id: string): Promise<void> {
  const item = await tx<SavedItem | undefined>(['items'], 'readonly', (t) => t.objectStore('items').get(id))
  await tx(['items', 'chunks'], 'readwrite', (t) => {
    t.objectStore('items').delete(id)
    const n = item?.chunks ?? 0
    for (let i = 0; i < n; i++) t.objectStore('chunks').delete(`${id}:${i}`)
  })
  changed()
}

/** The saved file as one Blob, for <img>/<video> via an object URL. */
export async function savedBlob(id: string): Promise<Blob | null> {
  const item = await tx<SavedItem | undefined>(['items'], 'readonly', (t) => t.objectStore('items').get(id))
  if (!item?.complete) return null
  const parts: Blob[] = []
  for (let i = 0; i < item.chunks; i++) {
    const c = await tx<Blob | undefined>(['chunks'], 'readonly', (t) => t.objectStore('chunks').get(`${id}:${i}`))
    if (!c) return null
    parts.push(c)
  }
  return new Blob(parts, { type: item.mime })
}

export interface SaveRequest {
  id: string
  type: 'image' | 'video'
  name: string
  url: string
  thumbUrl: string
}

/**
 * Downloads `url` into offline storage, reporting progress 0...1.
 * Throws on network errors, quota errors or abort; partial data is removed.
 */
export async function saveForOffline(req: SaveRequest, onProgress: (p: number) => void, signal?: AbortSignal): Promise<void> {
  try {
    // Ask the browser not to evict our data under storage pressure (where supported).
    await navigator.storage?.persist?.()
  } catch {
    /* not available on http:// in some browsers */
  }
  const res = await fetch(req.url, { credentials: 'same-origin', signal })
  if (!res.ok || !res.body) throw new Error(`The sharing device answered ${res.status}.`)
  const total = Number(res.headers.get('Content-Length') ?? 0)
  const mime = res.headers.get('Content-Type')?.split(';')[0] ?? 'application/octet-stream'

  let thumb: Blob | undefined
  try {
    const t = await fetch(req.thumbUrl, { credentials: 'same-origin', signal })
    if (t.ok) thumb = await t.blob()
  } catch {
    /* a missing thumbnail is fine */
  }

  const base: SavedItem = { id: req.id, type: req.type, name: req.name, mime, size: 0, savedAt: Date.now(), chunks: 0, complete: false, thumb }
  await tx(['items'], 'readwrite', (t) => t.objectStore('items').put(base))

  const reader = res.body.getReader()
  let buffer: Uint8Array[] = []
  let buffered = 0
  let received = 0
  let chunks = 0
  const flush = async () => {
    if (!buffered) return
    const blob = new Blob(buffer as BlobPart[], { type: mime })
    const n = chunks
    await tx(['chunks'], 'readwrite', (t) => t.objectStore('chunks').put(blob, `${req.id}:${n}`))
    chunks++
    buffer = []
    buffered = 0
  }
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) break
      buffer.push(value)
      buffered += value.byteLength
      received += value.byteLength
      if (buffered >= CHUNK) await flush()
      onProgress(total ? Math.min(received / total, 1) : 0)
    }
    await flush()
    if (total && received !== total) throw new Error('The download was cut off.')
    await tx(['items'], 'readwrite', (t) => t.objectStore('items').put({ ...base, size: received, chunks, complete: true }))
    onProgress(1)
    changed()
  } catch (e) {
    // Clean up partial data.
    await tx(['items', 'chunks'], 'readwrite', (t) => {
      t.objectStore('items').delete(req.id)
      for (let i = 0; i <= chunks; i++) t.objectStore('chunks').delete(`${req.id}:${i}`)
    }).catch(() => {})
    if ((e as DOMException)?.name === 'QuotaExceededError') throw new Error('Not enough browser storage for this file.')
    throw e
  }
}

export async function storageEstimate(): Promise<{ usage: number; quota: number } | null> {
  try {
    const e = await navigator.storage?.estimate?.()
    return e && e.quota ? { usage: e.usage ?? 0, quota: e.quota } : null
  } catch {
    return null
  }
}
