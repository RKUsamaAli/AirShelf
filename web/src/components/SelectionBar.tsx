import { useEffect, useRef, useState } from 'preact/hooks'
import { api, canPlayHEVC, MediaItem, urls } from '../api'
import { isSaved, saveForOffline, storageEstimate } from '../offline'
import { bytes } from '../format'
import { Icon } from './Icon'

interface Props {
  selected: Map<string, MediaItem>
  onClear: () => void
  onDone: () => void
}

/** Pause between files, so browsers treat each download separately. */
const GAP_MS = 900

/** Below this much free browser storage, warn before saving. */
const LOW_SPACE = 100 * 1024 * 1024

/** Waits until the sharing device has the video ready (cloud download or conversion). */
async function preparedVideoUrl(item: MediaItem, signal: AbortSignal): Promise<string> {
  const compat = !canPlayHEVC()
  for (;;) {
    if (signal.aborted) throw new DOMException('Stopped', 'AbortError')
    const p = await api.prepareVideo(item.id, compat)
    if (p.ready) return urls.video(item, compat)
    await new Promise((r) => setTimeout(r, 1000))
  }
}

type Progress = { kind: 'download' | 'save'; done: number; total: number; part: number }

/**
 * The bar shown while selecting: count, Clear, and two ways to keep the
 * selection on this device:
 * - Download: each photo or video as its own file (laptops, phones).
 * - Save offline: kept inside this browser (TVs, anything without a
 *   Downloads folder), so it keeps playing after the sharing device is
 *   locked, closed or gone.
 */
export function SelectionBar({ selected, onClear, onDone }: Props) {
  const [progress, setProgress] = useState<Progress | null>(null)
  const [message, setMessage] = useState<string | null>(null)
  const cancelled = useRef(false)
  const abort = useRef<AbortController | null>(null)

  useEffect(() => () => {
    cancelled.current = true
    abort.current?.abort()
  }, [])

  const stop = () => {
    cancelled.current = true
    abort.current?.abort()
  }

  const saveOffline = async () => {
    const items = [...selected.values()]
    setMessage(null)
    const est = await storageEstimate()
    if (est && est.quota - est.usage < LOW_SPACE) {
      setMessage(`This browser has only ${bytes(Math.max(0, est.quota - est.usage))} of storage left. Free some space or save fewer items.`)
      return
    }
    cancelled.current = false
    const ctrl = new AbortController()
    abort.current = ctrl
    let saved = 0
    let skipped = 0
    let error: string | null = null
    for (let i = 0; i < items.length; i++) {
      if (cancelled.current) break
      const item = items[i]
      setProgress({ kind: 'save', done: i, total: items.length, part: 0 })
      try {
        if (await isSaved(item.id)) {
          skipped++
          continue
        }
        const url = item.type === 'video' ? await preparedVideoUrl(item, ctrl.signal) : urls.display(item)
        await saveForOffline(
          { id: item.id, type: item.type, name: item.name ?? item.id, url, thumbUrl: urls.thumb(item.id, item.version, 300) },
          (p) => setProgress({ kind: 'save', done: i, total: items.length, part: p }),
          ctrl.signal,
        )
        saved++
      } catch (e) {
        if ((e as DOMException)?.name === 'AbortError') break
        error = (e as Error).message || 'Saving failed.'
        break
      }
    }
    setProgress(null)
    abort.current = null
    const kept = saved + skipped
    if (error) setMessage(`Saved ${kept} of ${items.length}. ${error}`)
    else if (cancelled.current) setMessage(`Stopped. Saved ${kept} of ${items.length}.`)
    else {
      setMessage(null)
      onDone()
    }
  }

  const download = async () => {
    const items = [...selected.values()]
    cancelled.current = false
    setMessage(null)
    setProgress({ kind: 'download', done: 0, total: items.length, part: 0 })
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
      setProgress({ kind: 'download', done: i + 1, total: items.length, part: 0 })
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
          <span class="selection-count" role="status">
            {progress.kind === 'download'
              ? `Downloading ${progress.done} of ${progress.total}…`
              : `Saving ${progress.done + 1} of ${progress.total}${progress.part ? ` · ${Math.round(progress.part * 100)}%` : '…'}`}
          </span>
          <button class="btn small" onClick={stop}>
            Stop
          </button>
        </>
      ) : (
        <>
          <span class="selection-count" role={message ? 'alert' : undefined}>
            {message ?? (n === 0 ? 'Tap photos and videos to select them' : `${n} selected`)}
          </span>
          {n > 0 && (
            <button class="btn small" onClick={onClear}>
              Clear
            </button>
          )}
          <button class="btn small" onClick={saveOffline} disabled={n === 0} title="Keep them in this browser, so they play even when the sharing device is locked or gone. Best for TVs.">
            <Icon name="save" size={16} /> Save offline
          </button>
          <button class="btn small primary" onClick={download} disabled={n === 0} title="Each file downloads separately. Your browser may ask to allow multiple downloads.">
            <Icon name="download" size={16} /> Download
          </button>
        </>
      )}
    </div>
  )
}
