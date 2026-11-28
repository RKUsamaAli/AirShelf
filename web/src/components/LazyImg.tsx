import { useEffect, useRef, useState } from 'preact/hooks'

// One shared IntersectionObserver for every thumbnail: an <img> only gets its
// src once it comes within 300 px of the viewport.
type Callback = (visible: boolean) => void
const callbacks = new WeakMap<Element, Callback>()
let observer: IntersectionObserver | null = null

function observe(el: Element, cb: Callback): () => void {
  if (typeof IntersectionObserver === 'undefined') {
    cb(true)
    return () => {}
  }
  if (!observer) {
    observer = new IntersectionObserver(
      (entries) => {
        for (const e of entries) callbacks.get(e.target)?.(e.isIntersecting)
      },
      { rootMargin: '200px 0px' },
    )
  }
  callbacks.set(el, cb)
  observer.observe(el)
  return () => {
    observer?.unobserve(el)
    callbacks.delete(el)
  }
}

interface Props {
  src: string
  alt?: string
  class?: string
}

/**
 * A thumbnail that loads only near the screen, at low priority, and cancels
 * its request when it scrolls away or is removed. Scrolling quickly through
 * thousands of photos must not leave hundreds of requests queued on the
 * sharing device, or the photo you open waits behind them (browsers allow
 * only six connections to one address).
 */
export function LazyImg({ src, alt = '', class: cls = '' }: Props) {
  const ref = useRef<HTMLDivElement>(null)
  const [near, setNear] = useState(false)
  const [url, setUrl] = useState<string | null>(null)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    if (!ref.current) return
    return observe(ref.current, setNear)
  }, [])

  useEffect(() => {
    setFailed(false)
    setUrl(null)
  }, [src])

  useEffect(() => {
    if (!near || url || failed) return
    const ctrl = new AbortController()
    let made: string | null = null
    // Browsers that support it put these behind the photo being viewed.
    const init: RequestInit & { priority?: string } = { signal: ctrl.signal, credentials: 'same-origin', priority: 'low' }
    fetch(src, init)
      .then((r) => {
        if (!r.ok) throw new Error(String(r.status))
        return r.blob()
      })
      .then((b) => {
        made = URL.createObjectURL(b)
        setUrl(made)
      })
      .catch((e) => {
        if ((e as DOMException)?.name !== 'AbortError') setFailed(true)
      })
    // Scrolled away (or removed) before it arrived: cancel it.
    return () => ctrl.abort()
  }, [near, src, url, failed])

  // Free the image memory when the tile goes.
  useEffect(() => () => {
    if (url) URL.revokeObjectURL(url)
  }, [url])

  return (
    <div ref={ref} class={`lazy ${cls} ${url ? 'is-loaded' : ''} ${failed ? 'is-failed' : ''}`}>
      {url && <img src={url} alt={alt} decoding="async" draggable={false} />}
    </div>
  )
}
