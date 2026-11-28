import { useEffect, useLayoutEffect, useRef, useState } from 'preact/hooks'
import { useForceUpdate } from '../hooks'
import { MediaItem, urls } from '../api'
import { MediaSource } from '../source'
import { count, date, bytes } from '../format'
import { isSaved, removeSaved, saveForOffline } from '../offline'
import { ZoomImage } from './ZoomImage'
import { VideoPlayer } from './VideoPlayer'
import { Icon } from './Icon'
import { isBackKey } from '../remote'

interface Props {
  source: MediaSource
  index: number
  onIndex: (index: number) => void
  onClose: () => void
}

export function Viewer({ source, index, onIndex, onClose }: Props) {
  const rerender = useForceUpdate()
  useEffect(() => source.subscribe(rerender), [source])
  useEffect(() => {
    source.ensure(index)
    if (index > 0) source.ensure(index - 1)
    source.ensure(index + 1)
  }, [source, index])

  const item = source.get(index)
  const total = source.total ?? 0
  const [playableUrl, setPlayableUrl] = useState<string | null>(null)
  const closeRef = useRef<HTMLButtonElement>(null)

  const go = (dir: -1 | 1) => {
    const next = index + dir
    if (next >= 0 && next < total) onIndex(next)
  }

  // Keyboard: arrows (also TV remotes), Escape to close. Attached before
  // paint and only once, reading the latest handlers through a ref, so a key
  // pressed right after the viewer opens is never missed.
  const keys = useRef({ go, onClose })
  keys.current = { go, onClose }
  useLayoutEffect(() => {
    const on = (e: KeyboardEvent) => {
      const inVideo = (e.target as HTMLElement)?.tagName === 'VIDEO'
      if (isBackKey(e)) {
        e.preventDefault()
        keys.current.onClose()
      } else if (!inVideo && e.key === 'ArrowRight') {
        e.preventDefault()
        keys.current.go(1)
      } else if (!inVideo && e.key === 'ArrowLeft') {
        e.preventDefault()
        keys.current.go(-1)
      }
    }
    window.addEventListener('keydown', on)
    return () => window.removeEventListener('keydown', on)
  }, [])

  useEffect(() => {
    closeRef.current?.focus({ preventScroll: true })
    const prev = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    return () => {
      document.body.style.overflow = prev
    }
  }, [])

  // Preload the neighbouring full-size photos, but only after the current one
  // has arrived, so they never compete with it for the connection.
  const preloadNeighbours = () => {
    for (const i of [index + 1, index - 1]) {
      const n = source.get(i)
      if (n?.type === 'image') new Image().src = urls.display(n)
    }
  }

  useEffect(() => {
    setPlayableUrl(item?.type === 'image' ? urls.display(item) : null)
  }, [item?.id])

  return (
    <div class="viewer" role="dialog" aria-modal="true" aria-label="Viewer">
      <header class="viewer-bar">
        <button ref={closeRef} class="icon-btn" onClick={onClose} aria-label="Close">
          <Icon name="close" />
        </button>
        <div class="viewer-title">
          <strong>{item?.name ?? ''}</strong>
          <span class="muted small">
            {item ? date(item.createdAt) : ''} · {count(index + 1)} / {count(total)}
            {item?.size ? ` · ${bytes(item.size)}` : ''}
          </span>
        </div>
        {item && <SaveButton item={item} url={playableUrl} />}
        {item && (
          <a class="icon-btn" href={urls.download(item)} download={item.name ?? ''} aria-label="Download original">
            <Icon name="download" />
          </a>
        )}
      </header>

      <div class="viewer-stage">
        {!item ? (
          <div class="spinner" />
        ) : item.type === 'image' ? (
          <ZoomImage
            src={urls.display(item)}
            fullSrc={urls.image(item)}
            placeholder={urls.thumb(item.id, item.version, 300)}
            alt={item.name ?? ''}
            onLoaded={preloadNeighbours}
            onSwipe={go}
            onDismiss={onClose}
          />
        ) : (
          <VideoPlayer item={item} onReady={setPlayableUrl} />
        )}
        {index > 0 && (
          <button class="nav-btn prev" onClick={() => go(-1)} aria-label="Previous">
            <Icon name="left" />
          </button>
        )}
        {index < total - 1 && (
          <button class="nav-btn next" onClick={() => go(1)} aria-label="Next">
            <Icon name="right" />
          </button>
        )}
      </div>
    </div>
  )
}

function SaveButton({ item, url }: { item: MediaItem; url: string | null }) {
  const [saved, setSaved] = useState(false)
  const [progress, setProgress] = useState<number | null>(null)
  const [error, setError] = useState<string | null>(null)
  const abort = useRef<AbortController | null>(null)

  useEffect(() => {
    let live = true
    setError(null)
    setProgress(null)
    isSaved(item.id)
      .then((s) => live && setSaved(s))
      .catch(() => live && setSaved(false))
    return () => {
      live = false
      abort.current?.abort()
    }
  }, [item.id])

  const start = async () => {
    if (!url) return
    setError(null)
    setProgress(0)
    const ctrl = new AbortController()
    abort.current = ctrl
    try {
      await saveForOffline(
        { id: item.id, type: item.type, name: item.name ?? item.id, url, thumbUrl: urls.thumb(item.id, item.version, 300) },
        setProgress,
        ctrl.signal,
      )
      setSaved(true)
    } catch (e) {
      if ((e as DOMException)?.name !== 'AbortError') setError((e as Error).message || 'Saving failed.')
    } finally {
      setProgress(null)
    }
  }

  if (progress !== null) {
    return (
      <button class="btn small saving" onClick={() => abort.current?.abort()} aria-label="Cancel saving">
        <span class="ring" style={`--p:${Math.round(progress * 100)}`} />
        {Math.round(progress * 100)}%
      </button>
    )
  }
  if (saved) {
    return (
      <button class="btn small is-saved" onClick={() => removeSaved(item.id).then(() => setSaved(false))} title="Saved on this device. Tap to remove.">
        <Icon name="check" /> Saved
      </button>
    )
  }
  return (
    <button class="btn small" onClick={start} disabled={!url} title={error ?? 'Keep a copy in this browser to view without a connection'}>
      <Icon name="save" /> {error ? 'Retry save' : 'Save offline'}
    </button>
  )
}
