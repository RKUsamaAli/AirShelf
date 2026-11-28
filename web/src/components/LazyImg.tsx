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
      { rootMargin: '300px 0px' },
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

export function LazyImg({ src, alt = '', class: cls = '' }: Props) {
  const ref = useRef<HTMLDivElement>(null)
  const [visible, setVisible] = useState(false)
  const [loaded, setLoaded] = useState(false)
  const [failed, setFailed] = useState(false)

  useEffect(() => {
    setLoaded(false)
    setFailed(false)
  }, [src])

  useEffect(() => {
    if (!ref.current) return
    return observe(ref.current, (v) => v && setVisible(true))
  }, [])

  return (
    <div ref={ref} class={`lazy ${cls} ${loaded ? 'is-loaded' : ''} ${failed ? 'is-failed' : ''}`}>
      {visible && !failed && (
        <img src={src} alt={alt} decoding="async" draggable={false} onLoad={() => setLoaded(true)} onError={() => setFailed(true)} />
      )}
    </div>
  )
}
