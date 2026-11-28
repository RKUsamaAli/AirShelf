// TV remotes and keyboards: arrow keys move between anything you can click
// (like a TV app), OK/Enter activates, and the remote's Back button goes back.
//
// TV browsers (Samsung Tizen, LG webOS, Android TV…) start in a pointer mode;
// most switch to key mode once an arrow key is pressed and then send the keys
// to the page, which is what this handles.

/** True on TV browsers. Turns on "TV mode": bigger tiles and focus rings. */
export const isTV =
  typeof navigator !== 'undefined' &&
  /SMART-TV|SmartTV|Tizen|Web0S|webOS|NetCast|BRAVIA|AFT[A-Z]|Android TV|GoogleTV|CrKey|HbbTV|VIDAA|Roku|PhilipsTV/i.test(
    navigator.userAgent,
  )

/** Back buttons: Escape, and the codes Samsung (10009) and LG (461) remotes send. */
export function isBackKey(e: KeyboardEvent): boolean {
  return e.key === 'Escape' || e.key === 'GoBack' || e.key === 'BrowserBack' || e.keyCode === 10009 || e.keyCode === 461
}

const FOCUSABLE = 'a[href], button:not([disabled]), input:not([type=hidden]), [tabindex="0"], video[controls]'

type Dir = 'up' | 'down' | 'left' | 'right'
const DIRS: Record<string, Dir> = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right' }

function visible(el: HTMLElement): boolean {
  if (el.closest('[hidden], [inert]')) return false
  const r = el.getBoundingClientRect()
  if (r.width === 0 || r.height === 0) return false
  const s = getComputedStyle(el)
  return s.visibility !== 'hidden' && s.display !== 'none'
}

/** The open dialog (viewer, drawer) traps movement; otherwise the whole page. */
function scope(): ParentNode {
  const dialogs = document.querySelectorAll<HTMLElement>('[role="dialog"]')
  return dialogs.length ? dialogs[dialogs.length - 1] : document
}

/**
 * Moves focus to the nearest focusable element in a direction, scoring by
 * distance along the direction plus twice the sideways offset, so movement
 * stays in its row or column when it can.
 */
export function moveFocus(dir: Dir): boolean {
  const from = document.activeElement as HTMLElement | null
  const candidates = [...scope().querySelectorAll<HTMLElement>(FOCUSABLE)].filter((el) => el !== from && visible(el))
  if (!candidates.length) return false
  if (!from || from === document.body || !scope().contains(from)) {
    const first = candidates.find((el) => el.classList.contains('tile')) ?? candidates[0]
    first.focus()
    return true
  }
  const a = from.getBoundingClientRect()
  const ax = a.left + a.width / 2
  const ay = a.top + a.height / 2
  let best: HTMLElement | null = null
  let bestScore = Infinity
  for (const el of candidates) {
    const b = el.getBoundingClientRect()
    const bx = b.left + b.width / 2
    const by = b.top + b.height / 2
    let main: number, side: number
    switch (dir) {
      case 'right':
        if (b.left < a.right - 2) continue
        main = b.left - a.right
        side = Math.abs(by - ay)
        break
      case 'left':
        if (b.right > a.left + 2) continue
        main = a.left - b.right
        side = Math.abs(by - ay)
        break
      case 'down':
        if (b.top < a.bottom - 2) continue
        main = b.top - a.bottom
        side = Math.abs(bx - ax)
        break
      case 'up':
        if (b.bottom > a.top + 2) continue
        main = a.top - b.bottom
        side = Math.abs(bx - ax)
        break
    }
    const score = main + side * 2
    if (score < bestScore) {
      bestScore = score
      best = el
    }
  }
  if (!best) return false
  // Entering a menu lands on the current section, as in TV apps.
  const menu = best.closest('.nav, .tabbar')
  if (menu && !menu.contains(from)) {
    const current = menu.querySelector<HTMLElement>('a.active')
    if (current && visible(current)) best = current
  }
  best.focus({ preventScroll: true })
  best.scrollIntoView({ block: 'nearest', inline: 'nearest' })
  return true
}

/**
 * Installs the page-wide handler. Components that move focus themselves (the
 * photo grid, the viewer) call preventDefault, and this then stays out of it.
 */
export function installRemoteNavigation() {
  if (isTV) document.documentElement.classList.add('tv')
  window.addEventListener('keydown', (e) => {
    if (e.defaultPrevented || e.altKey || e.ctrlKey || e.metaKey) return
    const t = e.target as HTMLElement
    const typing = t?.tagName === 'INPUT' || t?.tagName === 'TEXTAREA'
    const dir = DIRS[e.key]
    // The photo grid moves between its own tiles; the viewer uses
    // left/right for previous/next photo.
    const owned = t?.classList?.contains('tile') || (document.querySelector('.viewer') && (dir === 'left' || dir === 'right'))
    if (dir && !typing && !owned && t?.tagName !== 'VIDEO') {
      if (moveFocus(dir)) e.preventDefault()
      return
    }
    // Remote Back outside any dialog: go back a page, like a TV app.
    if (isBackKey(e) && !typing && !document.querySelector('[role="dialog"]') && e.key !== 'Escape') {
      e.preventDefault()
      history.back()
    }
  })
}
