import { useEffect, useLayoutEffect, useRef, useState } from 'preact/hooks'
import { useForceUpdate } from '../hooks'
import { MediaItem, urls } from '../api'
import { MediaSource } from '../source'
import { duration } from '../format'
import { LazyImg } from './LazyImg'
import { isTV, moveFocus as moveFocusOnPage } from '../remote'
import { GridSkeleton } from './Skeleton'

interface Props {
  source: MediaSource
  onOpen: (index: number) => void
  emptyText?: string
  /** Called with the first item in view, for the month label. */
  onTopItem?: (item: MediaItem | undefined) => void
  /** Selection mode: clicks toggle items instead of opening them. */
  selecting?: boolean
  selected?: Map<string, MediaItem>
  onToggle?: (item: MediaItem) => void
}

const GAP = 3
const BUFFER_ROWS = 4
/** Scroll position per source, so switching tabs or closing the viewer keeps your place. */
const savedScroll = new Map<string, number>()

function columnsFor(width: number): number {
  // TVs are watched from the sofa: fewer, bigger photos.
  if (isTV) return Math.max(3, Math.min(8, Math.round(width / 300)))
  if (width < 360) return 3
  return Math.max(3, Math.min(12, Math.round(width / 170)))
}

/**
 * A virtualised thumbnail grid. Only rows near the viewport exist in the DOM,
 * so a 50,000-item library costs the same as a 100-item one. Pages of 100 are
 * loaded on demand for whatever range is on screen.
 */
export function Grid({ source, onOpen, emptyText = 'Nothing here yet.', onTopItem, selecting = false, selected, onToggle }: Props) {
  const ref = useRef<HTMLDivElement>(null)
  const rerender = useForceUpdate()
  const [width, setWidth] = useState(0)
  const [win, setWin] = useState({ scroll: 0, height: typeof window !== 'undefined' ? window.innerHeight : 800, top: 0 })
  const focusTarget = useRef<number | null>(null)
  const restored = useRef<string | null>(null)

  useEffect(() => source.subscribe(rerender), [source])
  useEffect(() => {
    source.ensure(0)
  }, [source, source.attempt])

  // Width tracking.
  useLayoutEffect(() => {
    const el = ref.current
    if (!el) return
    setWidth(el.clientWidth)
    if (typeof ResizeObserver === 'undefined') {
      const on = () => setWidth(el.clientWidth)
      window.addEventListener('resize', on)
      return () => window.removeEventListener('resize', on)
    }
    const ro = new ResizeObserver(() => setWidth(el.clientWidth))
    ro.observe(el)
    return () => ro.disconnect()
  }, [])

  // Scroll tracking (one update per frame).
  useEffect(() => {
    let frame = 0
    const measure = () => {
      frame = 0
      const el = ref.current
      if (!el) return
      const top = el.getBoundingClientRect().top + window.scrollY
      setWin({ scroll: window.scrollY, height: window.innerHeight, top })
      // Only record once this source's own position has been restored.
      if (restored.current === source.key) savedScroll.set(source.key, window.scrollY)
    }
    const on = () => {
      if (!frame) frame = requestAnimationFrame(measure)
    }
    window.addEventListener('scroll', on, { passive: true })
    window.addEventListener('resize', on)
    measure()
    return () => {
      window.removeEventListener('scroll', on)
      window.removeEventListener('resize', on)
      if (frame) cancelAnimationFrame(frame)
    }
  }, [source])

  // Restore the scroll position once the size is known.
  useLayoutEffect(() => {
    if (restored.current === source.key || source.total === null || !width) return
    restored.current = source.key
    window.scrollTo(0, savedScroll.get(source.key) ?? 0)
  }, [source, source.total, width])

  const total = source.total ?? 0
  const cols = columnsFor(width || 360)
  const cell = width ? (width - GAP * (cols - 1)) / cols : 120
  const rowH = cell + GAP
  const rows = Math.ceil(total / cols)
  const relTop = win.scroll - win.top
  const firstRow = Math.max(0, Math.floor(relTop / rowH) - BUFFER_ROWS)
  const lastRow = Math.min(rows - 1, Math.ceil((relTop + win.height) / rowH) + BUFFER_ROWS)
  const from = firstRow * cols
  const to = Math.min(total - 1, (lastRow + 1) * cols - 1)

  // The first fully visible row, under the sticky header.
  const topIndex = Math.max(0, Math.floor((relTop + 72) / rowH)) * cols
  const topItem = source.get(Math.min(topIndex, Math.max(0, total - 1)))
  useEffect(() => {
    onTopItem?.(topItem)
  }, [topItem?.id])

  useEffect(() => {
    if (total > 0 && to >= from) source.ensureRange(from, to)
  }, [source, from, to, total, source.attempt])

  // On a TV, select the first photo straight away so the remote works at once.
  useEffect(() => {
    if (!isTV || total === 0) return
    const active = document.activeElement
    if (active && active !== document.body) return
    ref.current?.querySelector<HTMLElement>('[data-index="0"]')?.focus({ preventScroll: true })
  }, [total > 0])

  // Move keyboard focus to a target index after it renders.
  useEffect(() => {
    const t = focusTarget.current
    if (t === null) return
    const el = ref.current?.querySelector<HTMLElement>(`[data-index="${t}"]`)
    if (el) {
      el.focus({ preventScroll: true })
      focusTarget.current = null
    }
  })

  const moveFocus = (index: number) => {
    const target = Math.max(0, Math.min(total - 1, index))
    const row = Math.floor(target / cols)
    const y = win.top + row * rowH
    const header = 140
    if (y < window.scrollY + header) window.scrollTo(0, Math.max(0, y - header))
    else if (y + rowH > window.scrollY + window.innerHeight) window.scrollTo(0, y + rowH - window.innerHeight + 8)
    // Focus right away when the tile is already rendered, so fast key
    // repeats act on the new position; otherwise focus after it renders.
    const el = ref.current?.querySelector<HTMLElement>(`[data-index="${target}"]`)
    if (el) {
      el.focus({ preventScroll: true })
      focusTarget.current = null
    } else {
      focusTarget.current = target
      rerender()
    }
  }

  // Logical keyboard position. It can run ahead of DOM focus while the
  // target tile is still being rendered, so fast key repeats aren't lost.
  const keyIndex = useRef<number | null>(null)

  const handleKey = (e: KeyboardEvent, from: number) => {
    const step: Record<string, number> = { ArrowRight: 1, ArrowLeft: -1, ArrowDown: cols, ArrowUp: -cols, PageDown: cols * 4, PageUp: -cols * 4 }
    let target: number | null = null
    if (e.key in step) target = from + step[e.key]
    else if (e.key === 'Home') target = 0
    else if (e.key === 'End') target = total - 1
    else if ((e.key === 'Enter' || e.key === ' ') && focusTarget.current !== null) {
      // Enter before the tile rendered: open it anyway.
      e.preventDefault()
      if (source.get(from)) onOpen(from)
      return
    }
    if (target === null) return
    // At the grid's left or top edge, hand over to the rest of the page
    // (sidebar, header buttons), like a TV app.
    if ((e.key === 'ArrowLeft' && from % cols === 0) || (e.key === 'ArrowUp' && from < cols)) {
      if (moveFocusOnPage(e.key === 'ArrowLeft' ? 'left' : 'up')) e.preventDefault()
      return
    }
    e.preventDefault()
    target = Math.max(0, Math.min(total - 1, target))
    keyIndex.current = target
    moveFocus(target)
  }

  useEffect(() => {
    const on = (e: KeyboardEvent) => {
      if (document.querySelector('.viewer')) return
      const t = e.target as HTMLElement
      const inGrid = !!ref.current && ref.current.contains(t) && t.dataset?.index !== undefined
      // Focus falls back to <body> when the focused tile scrolls out and is removed.
      const orphaned = t === document.body && keyIndex.current !== null
      if (!inGrid && !orphaned) return
      const from = focusTarget.current ?? (inGrid ? Number(t.dataset.index) : keyIndex.current!)
      handleKey(e, from)
    }
    window.addEventListener('keydown', on)
    return () => window.removeEventListener('keydown', on)
  })

  const onFocusIn = (e: FocusEvent) => {
    const i = Number((e.target as HTMLElement).dataset?.index)
    if (Number.isFinite(i)) keyIndex.current = i
  }

  if (source.total === null) {
    return (
      <div ref={ref} class={source.error ? 'grid-status' : 'grid-loading'}>
        {source.error ? <RetryBox source={source} /> : <GridSkeleton />}
      </div>
    )
  }
  if (total === 0) {
    return (
      <div ref={ref} class="grid-status">
        <p class="muted">{emptyText}</p>
      </div>
    )
  }

  const tiles = []
  for (let i = from; i <= to; i++) {
    const item = source.get(i)
    const row = Math.floor(i / cols)
    const col = i % cols
    const style = `transform:translate(${Math.round(col * (cell + GAP))}px,${Math.round(row * rowH)}px);width:${cell}px;height:${cell}px`
    // A tile opens the viewer even while its page is still loading; the viewer waits for it.
    const isSelected = !!item && !!selected?.has(item.id)
    tiles.push(
      <button
        key={i}
        class={`tile ${item ? '' : 'is-pending'} ${selecting ? 'is-selecting' : ''} ${isSelected ? 'is-selected' : ''}`}
        style={style}
        data-index={i}
        aria-label={item ? `${item.type === 'video' ? 'Video' : 'Photo'} ${i + 1} of ${total}` : 'Loading'}
        aria-pressed={selecting ? isSelected : undefined}
        onClick={() => (selecting ? item && onToggle?.(item) : onOpen(i))}
      >
        {selecting && item && (
          <span class="tile-check" aria-hidden="true">
            <svg viewBox="0 0 24 24">
              <path d="M6 12.5l4 4 8-9" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" />
            </svg>
          </span>
        )}
        {item && <LazyImg src={urls.thumb(item.id, item.version, cell > 300 ? 600 : 300)} />}
        {item?.type === 'video' && (
          <span class="tile-badge">
            <svg viewBox="0 0 16 16" aria-hidden="true">
              <path d="M5 3.5v9l7-4.5z" fill="currentColor" />
            </svg>
            {duration(item.duration)}
          </span>
        )}
      </button>,
    )
  }

  return (
    <div ref={ref} class="grid" style={`height:${Math.round(rows * rowH - GAP)}px`} onFocusIn={onFocusIn} role="grid" aria-rowcount={rows}>
      {tiles}
      {source.error ? (
        <div class="grid-error">
          <RetryBox source={source} />
        </div>
      ) : null}
    </div>
  )
}

function RetryBox({ source }: { source: MediaSource }) {
  return (
    <div class="retry">
      <p>Couldn't load from the sharing device.</p>
      <button class="btn" onClick={() => source.retry()}>
        Try again
      </button>
    </div>
  )
}
