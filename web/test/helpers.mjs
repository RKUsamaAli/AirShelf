// Shared setup for the browser tests: starts real gallerybeam-dev servers
// (the Swift server, not a mock) and a Chromium browser.
import { spawn, execFileSync } from 'node:child_process'
import { existsSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import path from 'node:path'
import { createRequire } from 'node:module'

const require = createRequire(import.meta.url)
export const { chromium } = require('playwright')

const here = path.dirname(fileURLToPath(import.meta.url))
export const repo = path.resolve(here, '../..')
export const webBuild = path.join(repo, 'ios/Gallerybeam/WebClient')
export const fixtures = path.join(repo, '.fixtures/media')
export const TOKEN = '0123456789abcdef0123456789abcdef'
export const PIN = '2468'
export const FRIEND_TOKEN = 'fedcba9876543210fedcba9876543210'
export const FRIEND_PIN = '1357'

const devBin = process.env.GALLERYBEAM_DEV_BIN ?? path.join(repo, 'ios/GallerybeamKit/.build/debug/gallerybeam-dev')

export function prerequisites() {
  if (!existsSync(devBin)) {
    execFileSync('swift', ['build', '--product', 'gallerybeam-dev'], { cwd: path.join(repo, 'ios/GallerybeamKit'), stdio: 'inherit' })
  }
  if (!existsSync(fixtures)) execFileSync(path.join(repo, 'scripts/make-fixtures.sh'), { stdio: 'inherit' })
  if (!existsSync(path.join(webBuild, 'index.html'))) {
    execFileSync('npx', ['vite', 'build'], { cwd: path.join(repo, 'web'), stdio: 'inherit' })
  }
}

let nextPort = 18000 + Math.floor(Math.random() * 1000)

/** Starts gallerybeam-dev and resolves once it prints its link. */
export async function startServer(args) {
  const port = nextPort++
  const proc = spawn(devBin, [...args, '--web', webBuild, '--host', '127.0.0.1', '--port', String(port), '--pin', PIN, '--token', TOKEN, '--idle', '0'], {
    stdio: ['ignore', 'pipe', 'pipe'],
  })
  let out = ''
  await new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('server did not start:\n' + out)), 30000)
    const on = (d) => {
      out += d
      if (out.includes('PIN:')) {
        clearTimeout(timer)
        resolve()
      }
    }
    proc.stdout.on('data', on)
    proc.stderr.on('data', on)
    proc.on('exit', (code) => reject(new Error(`server exited ${code}:\n${out}`)))
  })
  return {
    base: `http://127.0.0.1:${port}`,
    link: `http://127.0.0.1:${port}/?t=${TOKEN}`,
    stop: () => proc.kill('SIGKILL'),
  }
}

/** A page that records console errors and failed requests. */
export async function newPage(browser, opts = {}) {
  const context = await browser.newContext({ viewport: { width: 1280, height: 800 }, ...opts })
  const page = await context.newPage()
  page.errors = []
  page.on('pageerror', (e) => page.errors.push(String(e)))
  page.on('console', (m) => {
    if (m.type() === 'error' && !/Failed to load resource|net::ERR_/.test(m.text())) page.errors.push(m.text())
  })
  return page
}

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
