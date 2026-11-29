import { useEffect, useMemo, useState } from 'preact/hooks'
import { listSaved, onOfflineChange, removeSaved, SavedItem, savedBlob, storageEstimate } from '../offline'
import { bytes, count, date } from '../format'
import { Icon } from './Icon'
import { PageHeader } from './Shell'
import { ListSkeleton } from './Skeleton'
import { isBackKey } from '../remote'

/** Files saved in this browser. Works with the sharing device disconnected. */
export function Offline() {
  const [items, setItems] = useState<SavedItem[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [open, setOpen] = useState<SavedItem | null>(null)
  const [estimate, setEstimate] = useState<{ usage: number; quota: number } | null>(null)

  const load = () =>
    listSaved()
      .then((l) => {
        setItems(l)
        setError(null)
      })
      .catch((e) => setError((e as Error).message))

  useEffect(() => {
    load()
    storageEstimate().then(setEstimate)
    return onOfflineChange(() => {
      load()
      storageEstimate().then(setEstimate)
    })
  }, [])

  const total = items?.reduce((n, i) => n + i.size, 0) ?? 0
  const meta = items?.length ? `${count(items.length)} ${items.length === 1 ? 'item' : 'items'}${total ? ` · ${bytes(total)}` : ''}` : ' '

  return (
    <section class="offline">
      <PageHeader title="Saved offline" meta={items?.length ? meta : 'Photos and videos kept in this browser'} />
      {error ? (
        <div class="state">
          <p class="muted">{error}</p>
        </div>
      ) : !items ? (
        <ListSkeleton />
      ) : items.length === 0 ? (
        <div class="state empty">
          <span class="empty-icon">
            <Icon name="offline" size={28} />
          </span>
          <h2>Nothing saved yet</h2>
          <p class="muted">
            Select photos and videos (or open one) and choose <strong>Save offline</strong>. They stay in this browser
            and play even when the sharing device is locked or gone.
          </p>
        </div>
      ) : (
        <>
          <ul class="saved">
            {items.map((i) => (
              <li key={i.id}>
                <button class="saved-open" onClick={() => setOpen(i)} aria-label={`Open ${i.name}`}>
                  <Thumb blob={i.thumb} />
                  {i.type === 'video' && (
                    <span class="tile-badge">
                      <Icon name="play" size={12} />
                    </span>
                  )}
                </button>
                <div class="saved-meta">
                  <span class="saved-name">{i.name}</span>
                  <span class="muted small">
                    {i.type === 'video' ? 'Video' : 'Photo'} · {bytes(i.size)} · saved {date(i.savedAt)}
                  </span>
                </div>
                <button class="icon-btn" onClick={() => removeSaved(i.id)} aria-label={`Remove ${i.name}`} title="Remove from this device">
                  <Icon name="trash" />
                </button>
              </li>
            ))}
          </ul>
          <p class="hint">
            Keep this tab open while disconnected. Reopening the link needs the sharing device again.
            {estimate ? ` This browser allows about ${bytes(estimate.quota)}.` : ''}
          </p>
        </>
      )}
      {open && <OfflineViewer item={open} onClose={() => setOpen(null)} />}
    </section>
  )
}

function Thumb({ blob }: { blob?: Blob }) {
  const url = useMemo(() => (blob ? URL.createObjectURL(blob) : null), [blob])
  useEffect(
    () => () => {
      if (url) URL.revokeObjectURL(url)
    },
    [url],
  )
  return url ? (
    <img src={url} alt="" />
  ) : (
    <span class="folder-icon">
      <Icon name="album" size={28} />
    </span>
  )
}

function OfflineViewer({ item, onClose }: { item: SavedItem; onClose: () => void }) {
  const [url, setUrl] = useState<string | null>(null)
  const [missing, setMissing] = useState(false)

  useEffect(() => {
    let made: string | null = null
    savedBlob(item.id).then((b) => {
      if (!b) return setMissing(true)
      made = URL.createObjectURL(b)
      setUrl(made)
    })
    const onKey = (e: KeyboardEvent) => {
      if (isBackKey(e)) {
        e.preventDefault()
        onClose()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => {
      window.removeEventListener('keydown', onKey)
      if (made) URL.revokeObjectURL(made)
    }
  }, [item.id])

  return (
    <div class="viewer" role="dialog" aria-modal="true" aria-label={item.name}>
      <header class="viewer-bar">
        <button class="icon-btn" onClick={onClose} aria-label="Close" autoFocus>
          <Icon name="close" />
        </button>
        <div class="viewer-title">
          <strong>{item.name}</strong>
          <span class="muted small">Saved offline · {bytes(item.size)}</span>
        </div>
        {url && (
          <a class="icon-btn" href={url} download={item.name} aria-label="Save to this device">
            <Icon name="download" />
          </a>
        )}
      </header>
      <div class="viewer-stage">
        {missing ? (
          <p class="muted">This saved file is incomplete. Remove it and save it again.</p>
        ) : !url ? (
          <div class="spinner" />
        ) : item.type === 'video' ? (
          <video class="video" src={url} controls autoplay playsInline />
        ) : (
          <img class="still" src={url} alt={item.name} />
        )}
      </div>
    </div>
  )
}
