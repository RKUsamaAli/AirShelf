import { useEffect, useRef, useState } from 'preact/hooks'
import { api, ApiError } from '../api'
import { Mark, Wordmark } from './Icon'

/** 4-digit PIN entry with a big keypad, usable by touch, keyboard or TV remote. */
export function PinScreen({ onSuccess }: { onSuccess: () => void }) {
  const [pin, setPin] = useState('')
  const [message, setMessage] = useState<string | null>(null)
  const [lockedFor, setLockedFor] = useState(0)
  const [busy, setBusy] = useState(false)
  const input = useRef<HTMLInputElement>(null)

  useEffect(() => {
    input.current?.focus()
  }, [])

  useEffect(() => {
    if (lockedFor <= 0) return
    const t = setTimeout(() => setLockedFor((s) => s - 1), 1000)
    return () => clearTimeout(t)
  }, [lockedFor])

  const submit = async (value: string) => {
    if (value.length !== 4 || busy || lockedFor > 0) return
    setBusy(true)
    setMessage(null)
    try {
      await api.auth({ pin: value })
      onSuccess()
    } catch (e) {
      setPin('')
      if (e instanceof ApiError && e.code === 'locked') {
        setLockedFor(Number(e.body.retryAfter ?? 60))
        setMessage('Too many wrong PINs.')
      } else if (e instanceof ApiError && e.code === 'bad_credentials') {
        const left = Number(e.body.attemptsLeft ?? 0)
        setMessage(`Wrong PIN. ${left} ${left === 1 ? 'try' : 'tries'} left.`)
      } else if (e instanceof ApiError && e.code === 'blocked') {
        setMessage('The sharing device has disconnected you.')
      } else {
        setMessage("Can't reach the sharing device. Check you're on the same network.")
      }
      input.current?.focus()
    } finally {
      setBusy(false)
    }
  }

  const type = (d: string) => {
    if (lockedFor > 0) return
    const next = (pin + d).slice(0, 4)
    setPin(next)
    if (next.length === 4) submit(next)
  }

  return (
    <main class="pin">
      <div class="pin-card">
        <Mark size={44} />
        <div class="pin-brand"><Wordmark /></div>
        <h1>Enter the PIN</h1>
        <p class="muted">Find it in Gallerybeam on the sharing device, below the QR code.</p>
        <input
          ref={input}
          class="pin-input"
          inputMode="numeric"
          autoComplete="one-time-code"
          pattern="[0-9]*"
          maxLength={4}
          value={pin}
          aria-label="PIN"
          disabled={lockedFor > 0}
          onInput={(e) => {
            const v = (e.target as HTMLInputElement).value.replace(/\D/g, '').slice(0, 4)
            setPin(v)
            if (v.length === 4) submit(v)
          }}
        />
        <div class="pin-dots" aria-hidden="true">
          {[0, 1, 2, 3].map((i) => (
            <span class={i < pin.length ? 'on' : ''} />
          ))}
        </div>
        <p class={`pin-msg ${busy ? 'is-busy' : ''}`} role="status">
          {busy && 'Checking…'}
          {lockedFor > 0 ? `${message ?? ''} Try again in ${lockedFor} s.` : message}
        </p>
        <div class="keypad">
          {['1', '2', '3', '4', '5', '6', '7', '8', '9'].map((d) => (
            <button key={d} onClick={() => type(d)} disabled={lockedFor > 0}>
              {d}
            </button>
          ))}
          <button onClick={() => setPin(pin.slice(0, -1))} aria-label="Delete">
            <svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
              <path d="M9 6h10a1.5 1.5 0 011.5 1.5v9A1.5 1.5 0 0119 18H9l-5.5-6zM12.5 9.5l5 5M17.5 9.5l-5 5" />
            </svg>
          </button>
          <button onClick={() => type('0')} disabled={lockedFor > 0}>
            0
          </button>
          <button class="key-ok" onClick={() => submit(pin)} disabled={pin.length !== 4 || lockedFor > 0 || busy} aria-label="Unlock">
            {busy ? <span class="spinner small on-accent" aria-label="Checking" /> : 'Open'}
          </button>
        </div>
        <p class="pin-foot">Scanning the QR code signs you in without a PIN.</p>
      </div>
    </main>
  )
}
