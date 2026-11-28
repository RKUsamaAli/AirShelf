import { useEffect, useRef, useState } from 'preact/hooks'

interface Props {
  src: string
  alt: string
  /** Called for a horizontal swipe while not zoomed: -1 = previous, 1 = next. */
  onSwipe: (dir: -1 | 1) => void
  /** Called for a vertical swipe down while not zoomed. */
  onDismiss: () => void
}

interface View {
  scale: number
  x: number
  y: number
}

const MAX_SCALE = 6

/** Full-size image with pinch zoom, wheel zoom, double-tap zoom, drag to pan and swipe to navigate. */
export function ZoomImage({ src, alt, onSwipe, onDismiss }: Props) {
  const [view, setView] = useState<View>({ scale: 1, x: 0, y: 0 })
  const [loaded, setLoaded] = useState(false)
  const [failed, setFailed] = useState(false)
  const pointers = useRef(new Map<number, { x: number; y: number }>())
  const gesture = useRef<{ startDist: number; startScale: number; startX: number; startY: number; originX: number; originY: number; moved: boolean; t: number } | null>(null)
  const lastTap = useRef(0)
  const ref = useRef<HTMLDivElement>(null)
  const viewRef = useRef(view)
  viewRef.current = view

  useEffect(() => {
    setView({ scale: 1, x: 0, y: 0 })
    setLoaded(false)
    setFailed(false)
  }, [src])

  const clamp = (v: View): View => {
    const s = Math.min(MAX_SCALE, Math.max(1, v.scale))
    if (s === 1) return { scale: 1, x: 0, y: 0 }
    const el = ref.current
    const w = el?.clientWidth ?? 0
    const h = el?.clientHeight ?? 0
    const mx = (w * (s - 1)) / 2
    const my = (h * (s - 1)) / 2
    return { scale: s, x: Math.min(mx, Math.max(-mx, v.x)), y: Math.min(my, Math.max(-my, v.y)) }
  }

  const zoomAt = (clientX: number, clientY: number, nextScale: number) => {
    const el = ref.current
    if (!el) return
    const r = el.getBoundingClientRect()
    const cx = clientX - r.left - r.width / 2
    const cy = clientY - r.top - r.height / 2
    const v = viewRef.current
    const k = nextScale / v.scale
    setView(clamp({ scale: nextScale, x: cx - (cx - v.x) * k, y: cy - (cy - v.y) * k }))
  }

  const onPointerDown = (e: PointerEvent) => {
    ;(e.currentTarget as HTMLElement).setPointerCapture?.(e.pointerId)
    pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY })
    const pts = [...pointers.current.values()]
    const v = viewRef.current
    gesture.current = {
      startDist: pts.length >= 2 ? Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y) : 0,
      startScale: v.scale,
      startX: v.x,
      startY: v.y,
      originX: pts.length >= 2 ? (pts[0].x + pts[1].x) / 2 : e.clientX,
      originY: pts.length >= 2 ? (pts[0].y + pts[1].y) / 2 : e.clientY,
      moved: false,
      t: Date.now(),
    }
  }

  const onPointerMove = (e: PointerEvent) => {
    if (!pointers.current.has(e.pointerId) || !gesture.current) return
    pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY })
    const g = gesture.current
    const pts = [...pointers.current.values()]
    if (pts.length >= 2 && g.startDist > 0) {
      const dist = Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y)
      g.moved = true
      zoomAt(g.originX, g.originY, (g.startScale * dist) / g.startDist)
      return
    }
    const dx = e.clientX - g.originX
    const dy = e.clientY - g.originY
    if (Math.abs(dx) > 6 || Math.abs(dy) > 6) g.moved = true
    if (viewRef.current.scale > 1) setView(clamp({ scale: viewRef.current.scale, x: g.startX + dx, y: g.startY + dy }))
  }

  const onPointerUp = (e: PointerEvent) => {
    const g = gesture.current
    const wasSingle = pointers.current.size === 1
    pointers.current.delete(e.pointerId)
    if (!g || !wasSingle) return
    gesture.current = null
    const dx = e.clientX - g.originX
    const dy = e.clientY - g.originY
    if (viewRef.current.scale === 1 && g.startScale === 1) {
      if (Math.abs(dx) > 60 && Math.abs(dx) > Math.abs(dy) * 1.5) return onSwipe(dx < 0 ? 1 : -1)
      if (dy > 90 && Math.abs(dy) > Math.abs(dx) * 1.5) return onDismiss()
    }
    if (!g.moved && Date.now() - g.t < 300) {
      const now = Date.now()
      if (now - lastTap.current < 300) {
        lastTap.current = 0
        if (viewRef.current.scale > 1) setView({ scale: 1, x: 0, y: 0 })
        else zoomAt(e.clientX, e.clientY, 2.5)
      } else lastTap.current = now
    }
  }

  const onWheel = (e: WheelEvent) => {
    e.preventDefault()
    const factor = Math.exp(-e.deltaY * (e.ctrlKey ? 0.01 : 0.002))
    zoomAt(e.clientX, e.clientY, viewRef.current.scale * factor)
  }

  useEffect(() => {
    const el = ref.current
    if (!el) return
    el.addEventListener('wheel', onWheel, { passive: false })
    return () => el.removeEventListener('wheel', onWheel)
  })

  return (
    <div
      ref={ref}
      class="zoom"
      onPointerDown={onPointerDown}
      onPointerMove={onPointerMove}
      onPointerUp={onPointerUp}
      onPointerCancel={onPointerUp}
    >
      {!loaded && !failed && <div class="spinner" aria-label="Loading" />}
      {failed && <p class="muted">This photo couldn't be loaded.</p>}
      <img
        src={src}
        alt={alt}
        draggable={false}
        class={loaded ? 'is-loaded' : ''}
        style={`transform:translate(${view.x}px,${view.y}px) scale(${view.scale})`}
        onLoad={() => setLoaded(true)}
        onError={() => setFailed(true)}
      />
    </div>
  )
}
