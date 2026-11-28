import { ComponentChildren } from 'preact'
import { useEffect, useRef, useState } from 'preact/hooks'
import { Info } from '../api'
import { href, Route } from '../router'
import { count, bytes } from '../format'
import { useTheme, ThemePref } from '../theme'
import { listSaved, onOfflineChange, storageEstimate } from '../offline'
import { Icon, Mark, Wordmark } from './Icon'
import { isBackKey } from '../remote'

declare const __APP_VERSION__: string

interface NavItem {
  route: Route
  label: string
  icon: string
  n?: number
}

function navItems(info: Info | null, saved: number | null): NavItem[] {
  const all: NavItem[] = [
    { route: { page: 'images' }, label: 'Photos', icon: 'photos', n: info?.images },
    { route: { page: 'videos' }, label: 'Videos', icon: 'videos', n: info?.videos },
    { route: { page: 'folders', parent: null }, label: 'Albums', icon: 'albums' },
    { route: { page: 'offline' }, label: 'Saved', icon: 'offline', n: saved ?? undefined },
  ]
  // A connection that shares a selection has no albums.
  return info?.scope === 'selection' ? all.filter((i) => i.route.page !== 'folders') : all
}

const isActive = (item: Route, current: Route) =>
  item.page === current.page || (item.page === 'folders' && current.page === 'album')

/** Count of saved items and storage used, kept up to date. */
function useSavedSummary() {
  const [saved, setSaved] = useState<number | null>(null)
  const [usage, setUsage] = useState<number | null>(null)
  useEffect(() => {
    const load = () => {
      listSaved()
        .then((l) => setSaved(l.length))
        .catch(() => setSaved(null))
      storageEstimate().then((e) => setUsage(e?.usage ?? null))
    }
    load()
    return onOfflineChange(load)
  }, [])
  return { saved, usage }
}

interface ShellProps {
  info: Info | null
  online: boolean
  route: Route
  children: ComponentChildren
}

export function Shell({ info, online, route, children }: ShellProps) {
  const { saved, usage } = useSavedSummary()
  const [drawer, setDrawer] = useState(false)
  const items = navItems(info, saved)

  // Close the drawer on navigation.
  useEffect(() => setDrawer(false), [href(route)])

  return (
    <div class="shell">
      <aside class="sidebar" aria-label="Gallerybeam">
        <SidebarBody info={info} online={online} route={route} items={items} usage={usage} />
      </aside>

      <header class="topbar">
        <button class="icon-btn" onClick={() => setDrawer(true)} aria-label="Menu" aria-expanded={drawer}>
          <Icon name="menu" />
        </button>
        <Mark size={24} />
        <span class="topbar-title">
          <span class="topbar-device">{info?.name ?? 'Gallerybeam'}</span>
          <span class="topbar-status">
            <span class={`status-dot ${online ? 'ok' : 'warn'}`} />
            {online ? 'Connected' : 'Not reachable'}
          </span>
        </span>
      </header>

      <div class="main">
        {children}
      </div>

      <nav class="tabbar" aria-label="Sections">
        {items.map((i) => (
          <a key={i.label} href={href(i.route)} class={isActive(i.route, route) ? 'active' : ''} aria-current={isActive(i.route, route) ? 'page' : undefined}>
            <Icon name={i.icon} size={22} />
            <span>{i.label}</span>
          </a>
        ))}
      </nav>

      {drawer && <Drawer onClose={() => setDrawer(false)}>
        <SidebarBody info={info} online={online} route={route} items={items} usage={usage} />
      </Drawer>}
    </div>
  )
}

function SidebarBody({ info, online, route, items, usage }: { info: Info | null; online: boolean; route: Route; items: NavItem[]; usage: number | null }) {
  return (
    <div class="sidebar-body">
      <div class="brand">
        <Mark size={30} />
        <Wordmark />
      </div>

      <div class={`device ${online ? '' : 'is-offline'}`}>
        <Icon name="share" size={18} />
        <div>
          <div class="device-name">{info?.name ?? 'Sharing device'}</div>
          <div class="device-status">
            <span class={`status-dot ${online ? 'ok' : 'warn'}`} />
            {online ? 'Connected' : 'Not reachable'}
          </div>
          {info?.scope === 'selection' && info.shareName && <div class="device-share">Shared with you: {info.shareName}</div>}
        </div>
      </div>

      <nav class="nav" aria-label="Sections">
        {items.map((i) => (
          <a key={i.label} href={href(i.route)} class={isActive(i.route, route) ? 'active' : ''} aria-current={isActive(i.route, route) ? 'page' : undefined}>
            <Icon name={i.icon} />
            <span class="nav-label">{i.label === 'Saved' ? 'Saved offline' : i.label}</span>
            {i.n !== undefined && i.n > 0 && <span class="nav-count">{count(i.n)}</span>}
          </a>
        ))}
      </nav>

      <div class="sidebar-foot">
        <ThemeSwitch />
        <dl class="facts">
          {usage !== null && usage > 0 && (
            <div>
              <dt>Saved on this device</dt>
              <dd>{bytes(usage)}</dd>
            </div>
          )}
          <div>
            <dt>Version</dt>
            <dd>
              {typeof __APP_VERSION__ !== 'undefined' ? __APP_VERSION__ : '1.0'}
              {info?.appVersion ? ` · app ${info.appVersion}` : ''}
            </dd>
          </div>
        </dl>
        <p class="foot-note">Private and local: everything stays on your local network.</p>
      </div>
    </div>
  )
}

/**
 * Pinned to the top of the window, above every page and the viewer, for as
 * long as the sharing device can't be reached. Its height is published as
 * --offline-h so sticky headers and overlays move down to make room.
 */
export function OfflineBar({ name }: { name?: string }) {
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const root = document.documentElement
    const el = ref.current
    if (!el) return
    const set = () => root.style.setProperty('--offline-h', `${el.offsetHeight}px`)
    set()
    const ro = typeof ResizeObserver !== 'undefined' ? new ResizeObserver(set) : null
    ro?.observe(el)
    root.classList.add('is-offline')
    return () => {
      ro?.disconnect()
      root.classList.remove('is-offline')
      root.style.removeProperty('--offline-h')
    }
  }, [])
  return (
    <div class="offline-bar" role="alert" ref={ref}>
      <Icon name="wifi" size={18} />
      <span>
        <strong>Can't reach {name ?? 'the sharing device'}.</strong> Keep Gallerybeam open on it and stay on the same
        network. Saved items still play.
      </span>
      <span class="offline-bar-retry" aria-hidden="true">
        <span class="spinner small" /> Reconnecting
      </span>
    </div>
  )
}

export function ThemeSwitch() {
  const [pref, setPref] = useTheme()
  const options: { value: ThemePref; label: string; icon: string }[] = [
    { value: 'system', label: 'System', icon: 'system' },
    { value: 'light', label: 'Light', icon: 'sun' },
    { value: 'dark', label: 'Dark', icon: 'moon' },
  ]
  return (
    <div class="theme-switch">
      <span class="theme-label" id="theme-label">
        Appearance
      </span>
      <div class="segmented" role="radiogroup" aria-labelledby="theme-label">
        {options.map((o) => (
          <button
            key={o.value}
            role="radio"
            aria-checked={pref === o.value}
            class={pref === o.value ? 'on' : ''}
            onClick={() => setPref(o.value)}
            title={o.label}
          >
            <Icon name={o.icon} size={16} />
            <span>{o.label}</span>
          </button>
        ))}
      </div>
    </div>
  )
}

function Drawer({ onClose, children }: { onClose: () => void; children: ComponentChildren }) {
  const panel = useRef<HTMLDivElement>(null)
  useEffect(() => {
    panel.current?.querySelector<HTMLElement>('a, button')?.focus()
    const onKey = (e: KeyboardEvent) => {
      if (isBackKey(e)) {
        e.preventDefault()
        onClose()
      }
    }
    window.addEventListener('keydown', onKey)
    const prev = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    return () => {
      window.removeEventListener('keydown', onKey)
      document.body.style.overflow = prev
    }
  }, [])
  return (
    <div class="drawer" role="dialog" aria-modal="true" aria-label="Menu">
      <div class="drawer-scrim" onClick={onClose} />
      <div class="drawer-panel" ref={panel}>
        <button class="icon-btn drawer-close" onClick={onClose} aria-label="Close menu">
          <Icon name="close" />
        </button>
        {children}
      </div>
    </div>
  )
}

/** Title row at the top of each page. */
export function PageHeader({ title, meta, crumbs, aside }: { title: string; meta?: ComponentChildren; crumbs?: ComponentChildren; aside?: ComponentChildren }) {
  return (
    <div class="page-head">
      <div class="page-head-text">
        {crumbs}
        <h1>{title}</h1>
        {meta && <p class="page-meta">{meta}</p>}
      </div>
      {aside && <div class="page-aside">{aside}</div>}
    </div>
  )
}
