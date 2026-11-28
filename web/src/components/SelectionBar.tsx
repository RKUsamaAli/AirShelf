import { useEffect, useRef, useState } from 'preact/hooks'
import { MediaItem, urls } from '../api'
import { Icon } from './Icon'

interface Props {
  selected: Map<string, MediaItem>
  onClear: () => void
  onDone: () => void
}

/** Pause between files, so browsers treat each download separately. */
const GAP_MS = 900

/**
 * The bar shown while selecting: count, Clear, and Download, which saves
 * every selected photo or video as its own file, one after another.
 */
export function SelectionBar({ selected, onClear, onDone }: Props) {
  const [progress, setProgress] = useState<{ done: number; total: number } | null>(null)
  const cancelled = useRef(false)

  useEffect(() => () => {
    cancelled.current = true
  }, [])

  const download = async () => {
    const items = [...selected.values()]
    cancelled.current = false
    setProgress({ done: 0, total: items.length })
    for (let i = 0; i < items.length; i++) {
      if (cancelled.current) break
      const item = items[i]
      const a = document.createElement('a')
      a.href = urls.download(item)
      a.download = item.name ?? ''
      a.rel = 'noopener'
      document.body.appendChild(a)
      a.click()
      a.remove()
      setProgress({ done: i + 1, total: items.length })
      if (i < items.length - 1) await new Promise((r) => setTimeout(r, GAP_MS))
    }
    setProgress(null)
    if (!cancelled.current) onDone()
  }

  const n = selected.size
  return (
    <div class="selection-bar" role="toolbar" aria-label="Selection">
      {progress ? (
        <>
          <span class="spinner small" />
          <span class="selection-count">
            Downloading {progress.done} of {progress.total}…
          </span>
          <button class="btn small" onClick={() => (cancelled.current = true)}>
            Stop
          </button>
        </>
      ) : (
        <>
          <span class="selection-count">{n === 0 ? 'Tap photos and videos to select them' : `${n} selected`}</span>
          {n > 0 && (
            <button class="btn small" onClick={onClear}>
              Clear
            </button>
          )}
          <button class="btn small primary" onClick={download} disabled={n === 0} title="Each file downloads separately. Your browser may ask to allow multiple downloads.">
            <Icon name="download" size={16} /> Download
          </button>
        </>
      )}
    </div>
  )
}
