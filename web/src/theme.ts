import { useEffect, useState } from 'preact/hooks'

// Appearance: follow the system, or force light or dark. The choice is a
// per-browser convenience, so it lives in localStorage (and the page works
// without it).

export type ThemePref = 'system' | 'light' | 'dark'
const KEY = 'gallerybeam.theme'

function read(): ThemePref {
  try {
    const v = localStorage.getItem(KEY)
    if (v === 'light' || v === 'dark' || v === 'system') return v
  } catch {
    /* storage blocked */
  }
  return 'system'
}

function systemDark(): boolean {
  return typeof matchMedia !== 'undefined' && matchMedia('(prefers-color-scheme: dark)').matches
}

export function apply(pref: ThemePref) {
  const root = document.documentElement
  if (pref === 'system') root.removeAttribute('data-theme')
  else root.setAttribute('data-theme', pref)
  const dark = pref === 'dark' || (pref === 'system' && systemDark())
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', dark ? '#121214' : '#ffffff')
}

const listeners = new Set<(p: ThemePref) => void>()
let current: ThemePref = typeof window !== 'undefined' ? read() : 'system'

export function setTheme(pref: ThemePref) {
  current = pref
  try {
    localStorage.setItem(KEY, pref)
  } catch {
    /* fine: applies for this visit only */
  }
  apply(pref)
  listeners.forEach((f) => f(pref))
}

export function useTheme(): [ThemePref, (p: ThemePref) => void] {
  const [pref, setPref] = useState(current)
  useEffect(() => {
    listeners.add(setPref)
    // Keep theme-color right when the system switches while on "system".
    const mq = typeof matchMedia !== 'undefined' ? matchMedia('(prefers-color-scheme: dark)') : null
    const onChange = () => current === 'system' && apply('system')
    mq?.addEventListener?.('change', onChange)
    return () => {
      listeners.delete(setPref)
      mq?.removeEventListener?.('change', onChange)
    }
  }, [])
  return [pref, setTheme]
}

// Apply before the first render so there's no flash of the wrong theme.
if (typeof window !== 'undefined') apply(current)
