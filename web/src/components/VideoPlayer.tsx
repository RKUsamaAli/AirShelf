import { useEffect, useState } from 'preact/hooks'
import { api, canPlayHEVC, MediaItem, urls } from '../api'

interface Props {
  item: MediaItem
  /** Lets the viewer know which URL is playable, for "Save for offline". */
  onReady?: (url: string | null) => void
}

/**
 * Asks the sharing device to prepare the video first: HEVC videos are
 * converted to H.264 when this browser can't play HEVC, and videos stored in
 * the cloud are downloaded first; both report progress until ready.
 */
export function VideoPlayer({ item, onReady }: Props) {
  const compat = !canPlayHEVC()
  const [state, setState] = useState<{ ready: boolean; progress: number; converted: boolean; error: string | null }>({
    ready: false,
    progress: 0,
    converted: false,
    error: null,
  })

  useEffect(() => {
    let cancelled = false
    let timer: ReturnType<typeof setTimeout> | undefined
    setState({ ready: false, progress: 0, converted: false, error: null })
    onReady?.(null)
    const poll = async () => {
      try {
        const p = await api.prepareVideo(item.id, compat)
        if (cancelled) return
        setState({ ready: p.ready, progress: p.progress, converted: p.converted, error: null })
        if (p.ready) onReady?.(urls.video(item, compat))
        else timer = setTimeout(poll, 1000)
      } catch {
        if (cancelled) return
        setState((s) => ({ ...s, error: "The sharing device couldn't prepare this video." }))
      }
    }
    poll()
    return () => {
      cancelled = true
      if (timer) clearTimeout(timer)
    }
  }, [item.id, item.version])

  if (state.error) {
    return (
      <div class="video-wait">
        <p>{state.error}</p>
      </div>
    )
  }
  if (!state.ready) {
    const pct = Math.round(state.progress * 100)
    return (
      <div class="video-wait">
        <div class="spinner" />
        <p>{state.converted ? 'Converting the video so this browser can play it…' : 'Getting the video ready…'}</p>
        <div class="bar" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={pct}>
          <div style={`width:${pct}%`} />
        </div>
        <p class="muted small">{pct}%</p>
      </div>
    )
  }
  return (
    <video
      key={item.id}
      class="video"
      src={urls.video(item, compat)}
      poster={urls.thumb(item.id, item.version, 1024)}
      controls
      autoplay
      playsInline
      preload="metadata"
    />
  )
}
