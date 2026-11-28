import { useEffect, useState } from 'preact/hooks'
import { api, Crumb, FolderListing, urls } from '../api'
import { href } from '../router'
import { count } from '../format'
import { LazyImg } from './LazyImg'
import { Icon } from './Icon'

/** One level of folders and albums. Only that level is fetched. */
export function Folders({ parent }: { parent: string | null }) {
  const [listing, setListing] = useState<FolderListing | null>(null)
  const [error, setError] = useState(false)
  const [attempt, setAttempt] = useState(0)

  useEffect(() => {
    let live = true
    setListing(null)
    setError(false)
    api
      .folders(parent)
      .then((l) => live && setListing(l))
      .catch(() => live && setError(true))
    return () => {
      live = false
    }
  }, [parent, attempt])

  return (
    <section>
      <Breadcrumbs path={listing?.path ?? []} />
      {error ? (
        <div class="retry">
          <p>Couldn't load folders from the phone.</p>
          <button class="btn" onClick={() => setAttempt((a) => a + 1)}>
            Try again
          </button>
        </div>
      ) : !listing ? (
        <div class="grid-status">
          <div class="spinner" />
        </div>
      ) : listing.folders.length === 0 ? (
        <p class="muted pad">No albums here.</p>
      ) : (
        <ul class="folders">
          {listing.folders.map((f) => (
            <li key={f.id}>
              <a class="folder" href={f.kind === 'folder' ? href({ page: 'folders', parent: f.id }) : href({ page: 'album', id: f.id })}>
                <div class="folder-cover">
                  {f.coverId ? (
                    <LazyImg src={urls.thumb(f.coverId, f.coverVersion, 300)} />
                  ) : (
                    <span class="folder-icon">
                      <Icon name={f.kind === 'folder' ? 'folder' : 'album'} size={40} />
                    </span>
                  )}
                </div>
                <span class="folder-name">{f.name}</span>
                <span class="muted small">
                  {f.kind === 'folder' ? `${count(f.count)} ${f.count === 1 ? 'item' : 'items'}` : count(f.count)}
                </span>
              </a>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}

/** Albums › Trips › Paris. The last crumb is the current page. */
export function Breadcrumbs({ path, album }: { path: Crumb[]; album?: boolean }) {
  const crumbs = path.map((c, i) => {
    const last = i === path.length - 1
    if (last) return <span aria-current="page">{c.name}</span>
    return <a href={href({ page: 'folders', parent: c.id })}>{c.name}</a>
  })
  return (
    <nav class="crumbs" aria-label="Breadcrumb">
      {path.length === 0 && !album ? <span aria-current="page">Albums</span> : <a href={href({ page: 'folders', parent: null })}>Albums</a>}
      {crumbs.map((c, i) => (
        <span key={i}>
          <span class="sep" aria-hidden="true">
            ›
          </span>
          {c}
        </span>
      ))}
    </nav>
  )
}
