// End-to-end tests of the web gallery against the real Swift server.
// Run with `npm test` (from web/). See docs/DEVELOPMENT.md.
import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { chromium, prerequisites, startServer, newPage, fixtures, TOKEN, PIN, FRIEND_TOKEN, FRIEND_PIN, sleep } from './helpers.mjs'

/** Clicks a section in whichever navigation is visible (sidebar, or the phone tab bar). */
const go = (page, label) => page.locator('.sidebar .nav a, .tabbar a').filter({ hasText: label }).locator('visible=true').first().click()
const navText = (page) => page.textContent('.sidebar .nav')

let browser, media, big

before(async () => {
  prerequisites()
  browser = await chromium.launch()
  media = await startServer(['--media', fixtures])
  big = await startServer(['--synthetic', '50000', '--video', `${fixtures}/Videos/clip_h264.mp4`])
})

after(async () => {
  await browser?.close()
  media?.stop()
  big?.stop()
})

test('link token signs in, is removed from the address bar, and the grid loads', async () => {
  const page = await newPage(browser)
  await page.goto(media.link)
  await page.waitForSelector('.tile img')
  assert.equal(new URL(page.url()).searchParams.get('t'), null, 'token must not stay in the URL')
  const cookies = await page.context().cookies()
  const session = cookies.find((c) => c.name === 'gallerybeam_session')
  assert.ok(session?.httpOnly, 'session cookie is HttpOnly')
  assert.match(await navText(page), /Photos\s*34/)
  assert.match(await navText(page), /Videos\s*3/)
  // Newest first: loose.jpg was touched last among the images.
  const firstLabel = await page.getAttribute('.tile[data-index="0"]', 'aria-label')
  assert.match(firstLabel, /Photo 1 of 34/)
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('PIN: wrong attempts are counted, lockout after five, right PIN works', async () => {
  const page = await newPage(browser, { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })
  await page.goto(media.base + '/')
  await page.waitForSelector('.keypad')
  const type = async (pin) => {
    for (const d of pin) await page.click(`.keypad button:text-is("${d}")`)
  }
  await type('1111')
  await page.waitForFunction(() => /Wrong PIN\. 4 tries left/.test(document.querySelector('.pin-msg')?.textContent ?? ''))
  await type(PIN)
  await page.waitForSelector('.tile img')
  assert.deepEqual(page.errors, [])
  await page.context().close()

  // A separate server so the lockout doesn't affect other tests.
  const s = await startServer(['--media', fixtures])
  const p2 = await newPage(browser)
  await p2.goto(s.base + '/')
  await p2.waitForSelector('.keypad')
  for (let i = 0; i < 5; i++) {
    await p2.fill('.pin-input', '')
    await p2.locator('.pin-input').pressSequentially('0000')
    await sleep(150)
  }
  await p2.waitForFunction(() => /Too many wrong PINs\. Try again in \d+ s/.test(document.querySelector('.pin-msg')?.textContent ?? ''))
  assert.equal(await p2.isDisabled('.keypad button:text-is("5")'), true)
  await p2.context().close()
  s.stop()
})

test('50,000 items: fast first paint, bounded DOM, jump to the end', async () => {
  const page = await newPage(browser)
  const t0 = Date.now()
  await page.goto(big.link)
  await page.waitForSelector('.tile img')
  const firstPaint = Date.now() - t0
  assert.ok(firstPaint < 1500, `first gallery paint took ${firstPaint} ms`)
  assert.match(await navText(page), /Photos\s*45,833/)

  const domTiles = await page.$$eval('.tile', (t) => t.length)
  assert.ok(domTiles < 200, `only nearby rows are in the DOM (${domTiles})`)

  // Jump to the very bottom: the last page loads without loading those in between.
  const requests = []
  page.on('request', (r) => r.url().includes('/api/media') && requests.push(r.url()))
  await page.evaluate(() => window.scrollTo(0, document.body.scrollHeight))
  await page.waitForSelector('.tile[data-index="45832"]:not(.is-pending)')
  assert.ok(requests.length <= 2, `jumping fetched ${requests.length} pages`)
  assert.ok((await page.$$eval('.tile', (t) => t.length)) < 200)

  // Scroll restoration when switching tabs and back.
  const y = await page.evaluate(() => window.scrollY)
  await go(page, 'Videos')
  await page.waitForSelector('.tile img')
  await go(page, 'Photos')
  await page.waitForSelector('.tile[data-index="45832"]')
  assert.ok(Math.abs((await page.evaluate(() => window.scrollY)) - y) < 5, 'scroll position kept')
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('keyboard / TV remote navigation in the grid and viewer', async () => {
  const page = await newPage(browser)
  await page.goto(big.link)
  await page.waitForSelector('.tile img')
  await page.focus('.tile[data-index="0"]')
  await page.keyboard.press('ArrowRight')
  await page.keyboard.press('ArrowDown')
  const cols = await page.evaluate(() => {
    const a = document.querySelector('.tile[data-index="0"]').getBoundingClientRect()
    let n = 1
    while (document.querySelector(`.tile[data-index="${n}"]`)?.getBoundingClientRect().top === a.top) n++
    return n
  })
  assert.equal(await page.evaluate(() => document.activeElement.dataset.index), String(1 + cols))
  // Far down: focus follows and the grid scrolls.
  for (let i = 0; i < 12; i++) await page.keyboard.press('PageDown')
  const idx = 1 + cols + 12 * cols * 4
  await page.waitForFunction((n) => document.activeElement?.dataset?.index === String(n), idx, { timeout: 5000 })
  assert.ok(await page.evaluate(() => window.scrollY > 1000))
  await page.keyboard.press('Enter')
  await page.waitForSelector('.viewer')
  assert.match(await page.textContent('.viewer-title'), new RegExp(`${(idx + 1).toLocaleString()} / 45,833`))
  await page.keyboard.press('ArrowRight')
  await page.waitForFunction((n) => document.querySelector('.viewer-title').textContent.includes(`${n} / 45,833`), (idx + 2).toLocaleString())
  await page.keyboard.press('Escape')
  await page.waitForSelector('.viewer', { state: 'detached' })
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('image viewer: full size, next/previous, swipe, Back closes it', async () => {
  const page = await newPage(browser, { viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })
  await page.goto(media.link)
  await page.waitForSelector('.tile img')
  await page.click('.tile[data-index="1"]')
  // The cached grid thumbnail shows at once, then the full photo replaces it.
  await page.waitForSelector('.zoom img.zoom-placeholder, .zoom img.is-loaded')
  await page.waitForSelector('.zoom img.is-loaded')
  assert.equal(await page.$('.zoom img.zoom-placeholder'), null, 'placeholder is removed once loaded')
  const src = await page.getAttribute('.zoom img.is-loaded', 'src')
  // The viewer shows a screen-sized version, not the original.
  assert.match(src, /^\/image\/[A-Za-z0-9_-]+\?v=\d+&max=(1280|2048|2560)$/)
  // The image fits the stage (no overflow).
  const fits = await page.evaluate(() => {
    const s = document.querySelector('.viewer-stage').getBoundingClientRect()
    const i = document.querySelector('.zoom img.is-loaded').getBoundingClientRect()
    return i.width <= s.width + 1 && i.height <= s.height + 1
  })
  assert.ok(fits)
  assert.match(await page.textContent('.viewer-title'), /2 \/ 34/)

  // Swipe left = next.
  const box = await page.locator('.zoom').boundingBox()
  await page.dispatchEvent('.zoom', 'pointerdown', { pointerId: 1, clientX: box.x + 300, clientY: box.y + 300, isPrimary: true })
  await page.dispatchEvent('.zoom', 'pointermove', { pointerId: 1, clientX: box.x + 150, clientY: box.y + 305, isPrimary: true })
  await page.dispatchEvent('.zoom', 'pointerup', { pointerId: 1, clientX: box.x + 60, clientY: box.y + 305, isPrimary: true })
  await page.waitForFunction(() => document.querySelector('.viewer-title').textContent.includes('3 / 34'))

  await page.goBack()
  await page.waitForSelector('.viewer', { state: 'detached' })
  assert.ok(!page.url().includes('view='), page.url())
  assert.ok(await page.isVisible('.tile'))
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('albums: nested folders, breadcrumbs, album grid', async () => {
  const page = await newPage(browser)
  await page.goto(media.link)
  await go(page, 'Albums')
  await page.waitForSelector('.folder')
  const names = await page.$$eval('.folder-name', (n) => n.map((x) => x.textContent))
  assert.deepEqual(names, ['All Photos', 'Videos', 'Unsorted', 'Camera', 'Trips', 'Videos'])
  await page.click('.folder:has-text("Trips")')
  await page.waitForFunction(() => document.querySelector('.page-head h1')?.textContent === 'Trips')
  await page.click('.folder:has-text("Paris")')
  await page.waitForSelector('.tile img')
  assert.equal(await page.$$eval('.tile', (t) => t.length), 5)
  assert.match(await page.textContent('.crumbs'), /Albums\s*\/\s*Trips/)
  assert.equal(await page.textContent('.page-head h1'), 'Paris')
  await page.click('.crumbs a:has-text("Trips")')
  await page.waitForSelector('.folder:has-text("Rome")')
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('video: HEVC is converted for this browser, then plays and seeks near the end', async () => {
  const page = await newPage(browser)
  await page.goto(media.link)
  await go(page, 'Videos')
  await page.waitForSelector('.tile img')

  // Chromium here has no HEVC decoder, so the client asks for compat=1.
  await page.click('.tile[aria-label^="Video"] >> nth=0')
  await page.waitForSelector('video.video', { timeout: 60000 })
  assert.match(await page.getAttribute('video.video', 'src'), /compat=1/)
  await page.waitForFunction(() => document.querySelector('video.video').readyState >= 2, null, { timeout: 30000 })
  await page.keyboard.press('Escape')

  // Big H.264 file: seek to near the end, which needs a Range request.
  const ranges = []
  page.on('request', (r) => r.url().includes('/video/') && r.headers().range && ranges.push(r.headers().range))
  const index = await page.$$eval('.tile', (tiles) => tiles.findIndex((t) => t.getAttribute('aria-label')?.startsWith('Video')))
  await page.evaluate(() => (location.hash = '#/videos'))
  // Find big_seek.mp4 by opening each video until the title matches.
  for (let i = 0; i < 3; i++) {
    await page.click(`.tile[data-index="${i}"]`)
    await page.waitForSelector('.viewer-title strong')
    if ((await page.textContent('.viewer-title strong')) === 'big_seek.mp4') break
    await page.keyboard.press('Escape')
    await page.waitForSelector('.viewer', { state: 'detached' })
  }
  assert.equal(await page.textContent('.viewer-title strong'), 'big_seek.mp4')
  await page.waitForFunction(() => document.querySelector('video.video')?.readyState >= 1, null, { timeout: 15000 })
  const ok = await page.evaluate(
    () =>
      new Promise((resolve) => {
        const v = document.querySelector('video.video')
        v.muted = true
        v.addEventListener('seeked', () => resolve({ t: v.currentTime, err: v.error?.code ?? null }), { once: true })
        v.currentTime = v.duration - 2
      }),
  )
  assert.ok(ok.t > 27, `seeked to ${ok.t}`)
  assert.equal(ok.err, null)
  assert.ok(index >= 0)
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('save for offline, then play it with the phone unreachable', async () => {
  const page = await newPage(browser)
  await page.goto(media.link)
  await go(page, 'Videos')
  await page.waitForSelector('.tile img')
  for (let i = 0; i < 3; i++) {
    await page.click(`.tile[data-index="${i}"]`)
    await page.waitForSelector('.viewer-title strong')
    if ((await page.textContent('.viewer-title strong')) === 'clip_h264.mp4') break
    await page.keyboard.press('Escape')
    await page.waitForSelector('.viewer', { state: 'detached' })
  }
  await page.waitForSelector('button:has-text("Save offline"):not([disabled])', { timeout: 15000 })
  await page.click('button:has-text("Save offline")')
  await page.waitForSelector('button:has-text("Saved")', { timeout: 30000 })
  await page.keyboard.press('Escape')

  // Cut the phone off: every request to the server now fails.
  await page.route('**/*', (route) => route.abort('internetdisconnected'))
  await page.waitForSelector('.offline-bar', { timeout: 15000 })
  assert.match(await page.textContent('.offline-bar'), /Can't reach/)

  await go(page, 'Saved')
  await page.waitForSelector('.saved li .saved-name') // not the loading skeleton
  assert.match(await page.textContent('.saved'), /clip_h264\.mp4/)
  await page.click('.saved-open')
  await page.waitForSelector('.viewer video')
  const playable = await page.waitForFunction(() => {
    const v = document.querySelector('.viewer video')
    return v && v.readyState >= 2 && v.duration > 11 && v.src.startsWith('blob:')
  }, null, { timeout: 15000 })
  assert.ok(await playable.jsonValue())
  await page.keyboard.press('Escape')

  // Phone back: banner goes away.
  await page.unroute('**/*')
  await page.waitForSelector('.offline-bar', { state: 'detached', timeout: 15000 })

  // Remove it again.
  await page.click('.saved li .icon-btn')
  await page.waitForSelector('text=Nothing saved yet')
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('download link serves the original as an attachment', async () => {
  const page = await newPage(browser)
  await page.goto(media.link)
  await page.waitForSelector('.tile img')
  await page.click('.tile[data-index="0"]')
  const [download] = await Promise.all([page.waitForEvent('download'), page.click('a[aria-label="Download original"]')])
  assert.equal(download.suggestedFilename(), 'loose.jpg')
  await page.context().close()
})

test('layout: no horizontal scroll on phone, tablet and TV widths; bundle has no external URLs', async () => {
  for (const viewport of [
    { width: 360, height: 740 },
    { width: 820, height: 1180 },
    { width: 1920, height: 1080 },
  ]) {
    const page = await newPage(browser, { viewport })
    await page.goto(media.link)
    await page.waitForSelector('.tile img')
    for (const tab of ['Photos', 'Albums', 'Saved']) {
      await go(page, tab)
      await sleep(300)
      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)
      assert.ok(overflow <= 0, `${viewport.width}px ${tab}: ${overflow}px horizontal overflow`)
    }
    // Tap targets in the header are at least 40 px tall.
    const h = await page.$$eval('.sidebar .nav a, .tabbar a', (as) =>
      Math.min(...as.filter((a) => a.offsetParent !== null).map((a) => a.getBoundingClientRect().height)),
    )
    assert.ok(h >= 40, `tab height ${h}`)
    assert.deepEqual(page.errors, [])
    await page.context().close()
  }
  const page = await newPage(browser)
  const external = []
  page.on('request', (r) => !r.url().startsWith(media.base) && !r.url().startsWith('data:') && !r.url().startsWith('blob:') && external.push(r.url()))
  await page.goto(media.link)
  await page.waitForSelector('.tile img')
  assert.deepEqual(external, [])
  await page.context().close()
})

test('kicked device is shown as disconnected (403 blocked)', async () => {
  const page = await newPage(browser)
  // Simulate the server answering "blocked" for this device.
  await page.route('**/api/info', (r) => r.fulfill({ status: 403, contentType: 'application/json', body: '{"error":"blocked"}' }))
  await page.goto(media.link)
  await page.waitForSelector('text=Disconnected')
  await page.context().close()
  assert.ok(TOKEN.length === 32)
})

test('a friend connection sees only its own items, with no albums', async () => {
  const s = await startServer(['--media', fixtures, '--connection', 'Ali:5', '--connection-token', FRIEND_TOKEN, '--connection-pin', FRIEND_PIN])
  try {
    const page = await newPage(browser)
    await page.goto(`${s.base}/?t=${FRIEND_TOKEN}`)
    await page.waitForSelector('.tile img')
    const nav = await page.textContent('.sidebar .nav')
    assert.doesNotMatch(nav, /Albums/, 'albums are hidden for a selection')
    assert.match(await page.textContent('.device'), /Shared with you: Ali/)
    const counts = await page.evaluate(() => fetch('/api/info').then((r) => r.json()))
    assert.equal(counts.images + counts.videos, 5)
    // Anything outside the connection is refused, even by direct URL.
    const all = await (await fetch(`${s.base}/api/media?t=${TOKEN}&limit=500`)).json()
    const mine = new Set((await page.evaluate(() => fetch('/api/media?limit=500').then((r) => r.json()))).items.map((i) => i.id))
    const other = all.items.find((i) => !mine.has(i.id))
    const status = await page.evaluate((id) => fetch(`/download/${id}`).then((r) => r.status), other.id)
    assert.equal(status, 404)
    await page.context().close()

    // The friend's PIN opens the same connection.
    const p2 = await newPage(browser)
    await p2.goto(s.base + '/')
    await p2.waitForSelector('.keypad')
    await p2.locator('.pin-input').pressSequentially(FRIEND_PIN)
    await p2.waitForSelector('.tile img')
    assert.match(await p2.textContent('.device'), /Ali/)
    assert.deepEqual(p2.errors, [])
    await p2.context().close()
  } finally {
    s.stop()
  }
})

test('select several items and download them one by one', async () => {
  const page = await newPage(browser, { acceptDownloads: true })
  await page.goto(media.link)
  await page.waitForSelector('.tile img')
  await page.click('.page-aside button:has-text("Select")')
  await page.waitForSelector('.selection-bar')
  // In selection mode a tap toggles instead of opening the viewer.
  for (const i of [0, 2, 3]) await page.click(`.tile[data-index="${i}"]`)
  await page.click('.tile[data-index="3"]') // untick one
  assert.equal(await page.$('.viewer'), null)
  assert.match(await page.textContent('.selection-count'), /2 selected/)
  assert.equal(await page.$$eval('.tile.is-selected', (t) => t.length), 2)
  const names = []
  page.on('download', (d) => names.push(d.suggestedFilename()))
  await page.click('.selection-bar button:has-text("Download")')
  await page.waitForSelector('.selection-bar', { state: 'detached', timeout: 15000 })
  await sleep(500)
  assert.equal(names.length, 2)
  assert.ok(names.includes('loose.jpg'), names.join(', '))
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('select several items and save them offline in one go', async () => {
  const page = await newPage(browser)
  await page.goto(media.link)
  await page.waitForSelector('.tile img')
  await page.click('.page-aside button:has-text("Select")')
  await page.waitForSelector('.selection-bar')
  for (const i of [0, 1, 2]) await page.click(`.tile[data-index="${i}"]`)
  assert.match(await page.textContent('.selection-count'), /3 selected/)
  await page.click('.selection-bar button:has-text("Save offline")')
  await page.waitForSelector('.selection-bar', { state: 'detached', timeout: 60000 })
  await page.evaluate(() => (location.hash = '#/offline'))
  await page.waitForSelector('ul.saved li')
  assert.equal(await page.$$eval('ul.saved li', (l) => l.length), 3)
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('TV remote: arrow keys reach every control, OK opens, Back closes', async () => {
  const page = await newPage(browser, {
    viewport: { width: 1920, height: 1080 },
    userAgent: 'Mozilla/5.0 (SMART-TV; LINUX; Tizen 7.0) AppleWebKit/537.36 (KHTML, like Gecko) 94.0.4606.31/7.0 TV Safari/537.36',
  })
  await page.goto(media.link)
  await page.waitForSelector('.tile img')
  assert.equal(await page.evaluate(() => document.documentElement.classList.contains('tv')), true)
  // The first photo is selected straight away, so the remote works at once.
  await page.waitForFunction(() => document.activeElement?.dataset?.index === '0')
  const focused = () => page.evaluate(() => {
    const a = document.activeElement
    return a?.dataset?.index ? `tile:${a.dataset.index}` : (a?.textContent ?? '').trim()
  })
  await page.keyboard.press('ArrowRight')
  assert.equal(await focused(), 'tile:1')
  await page.keyboard.press('ArrowLeft')
  await page.keyboard.press('ArrowLeft') // past the grid's edge, into the sidebar
  assert.match(await focused(), /Photos/)
  await page.keyboard.press('ArrowDown')
  assert.match(await focused(), /Videos/)
  await page.keyboard.press('ArrowRight') // back into the grid
  assert.match(await focused(), /^tile:/)
  // Up from the first row reaches the header's Select button.
  await page.evaluate(() => document.querySelector('.tile[data-index="0"]').focus())
  await page.keyboard.press('ArrowUp')
  assert.match(await focused(), /Select/)
  await page.keyboard.press('ArrowDown')
  assert.match(await focused(), /^tile:/)
  // OK opens the photo; Samsung's Back key (10009) closes it.
  const opened = Number((await focused()).replace('tile:', ''))
  await page.keyboard.press('Enter')
  await page.waitForSelector('.viewer')
  await page.waitForFunction((n) => document.querySelector('.viewer-title')?.textContent.includes(`${n} / 34`), opened + 1)
  await page.keyboard.press('ArrowRight')
  await page.waitForFunction((n) => document.querySelector('.viewer-title')?.textContent.includes(`${n} / 34`), opened + 2)
  await page.evaluate(() => window.dispatchEvent(new KeyboardEvent('keydown', { keyCode: 10009, bubbles: true })))
  await page.waitForSelector('.viewer', { state: 'detached' })
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('viewer: screen-sized photo first, original only after zooming in', async () => {
  const page = await newPage(browser)
  const requests = []
  page.on('request', (r) => r.url().includes('/image/') && requests.push(new URL(r.url()).search))
  await page.goto(media.link)
  await page.waitForSelector('.tile img')
  await page.click('.tile[data-index="1"]')
  await page.waitForSelector('.zoom img.is-loaded')
  await sleep(500)
  assert.ok(requests.length >= 1 && requests.every((q) => q.includes('max=')), `only sized requests: ${requests}`)
  // Zoom in with the wheel: the original is fetched and swapped in.
  const box = await page.locator('.zoom').boundingBox()
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2)
  for (let i = 0; i < 6; i++) await page.mouse.wheel(0, -200)
  await page.waitForFunction(() => !document.querySelector('.zoom img.is-loaded').src.includes('max='), null, { timeout: 10000 })
  assert.deepEqual(page.errors, [])
  await page.context().close()
})

test('a busy device: fast scrolling cancels stale thumbnails, the opened photo is quick', async () => {
  // Every thumbnail takes 400 ms, like a phone working through a backlog.
  const s = await startServer(['--synthetic', '50000', '--thumb-delay', '400'])
  try {
    const page = await newPage(browser)
    let aborted = 0
    page.on('requestfailed', (r) => r.url().includes('/thumb/') && aborted++)
    await page.goto(`${s.base}/?t=${TOKEN}`)
    await page.waitForSelector('.tile')
    // Fling through the grid.
    for (let y = 0; y < 60; y++) {
      await page.evaluate((y) => window.scrollTo(0, y * 2500), y)
      await sleep(40)
    }
    await sleep(300)
    assert.ok(aborted > 20, `stale thumbnail requests were cancelled (${aborted})`)
    // Open whatever is on screen: it must not wait behind the backlog.
    const index = await page.evaluate(() => {
      const t = [...document.querySelectorAll('.tile:not(.is-pending)')].find((t) => t.getBoundingClientRect().top > 100)
      return t?.dataset.index
    })
    const t0 = Date.now()
    await page.click(`.tile[data-index="${index}"]`)
    await page.waitForSelector('.zoom img.is-loaded', { timeout: 15000 })
    const ms = Date.now() - t0
    assert.ok(ms < 4000, `opened photo took ${ms} ms`)
    assert.deepEqual(page.errors, [])
    await page.context().close()
  } finally {
    s.stop()
  }
})
