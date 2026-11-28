import { useEffect, useMemo, useState } from 'preact/hooks'
import { listSaved, onOfflineChange, removeSaved, SavedItem, savedBlob, storageEstimate } from '../offline'
import { bytes } from '../format'
import { Icon } from './Icon'

/** Files saved in this browser. Works with the phone disconnected. */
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

  if (error) return <p class="muted pad">{error}</p>
  if (!items) return <div class="grid-status"><div class="spinner" /></div>

  return (
    <section class="offline">
      <p class="muted pad small">
        Saved items stay in this browser and play without the phone. Keep this tab open: reopening the link needs the phone
        again.
        {estimate ? ` Using ${bytes(estimate.usage)} of ${bytes(estimate.quota)}.` : ''}
      </p>
      {items.length === 0 ? (
        <p class="muted pad">Nothing saved yet. Open a photo or video and choose “Save offline”.</p>
      ) : (
        <ul class="saved">
          {items.map((i) => (
            <li key={i.id}>
              <button class="saved-open" onClick={() => setOpen(i)} aria-label={`Open ${i.name}`}>
                <Thumb blob={i.thumb} />
                {i.type === 'video' && (
                  <span class="tile-badge">
                    <Icon name="play" size={14} />
                  </span>
                )}
              </button>
              <div class="saved-meta">
                <span class="saved-name">{i.name}</span>
                <span class="muted small">{bytes(i.size)}</span>
              </div>
              <button class="icon-btn" onClick={() => removeSaved(i.id)} aria-label={`Remove ${i.name}`}>
                <Icon name="trash" />
              </button>
            </li>
          ))}
        </ul>
      )}
      {open && <OfflineViewer item={open} onClose={() => setOpen(null)} />}
    </section>
  )
}

function Thumb({ blob }: { blob?: Blob }) {
  const url = useMemo(() => (blob ? URL.createObjectURL(blob) : null), [blob])
  useEffect(() => () => {
    if (url) URL.revokeObjectURL(url)
  }, [url])
  return url ? <img src={url} alt="" /> : <span class="folder-icon"><Icon name="album" size={32} /></span>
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
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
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
