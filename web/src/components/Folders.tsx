import { useEffect, useState } from 'preact/hooks'
import { api, Crumb, FolderListing, urls } from '../api'
import { href } from '../router'
import { count } from '../format'
import { LazyImg } from './LazyImg'
import { Icon } from './Icon'
import { PageHeader } from './Shell'
import { FolderSkeleton, TextSkeleton } from './Skeleton'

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

  const path = listing?.path ?? []
  const here = path[path.length - 1]
  return (
    <section>
      <PageHeader
        title={parent ? here?.name ?? '' : 'Albums'}
        crumbs={parent ? <Breadcrumbs path={path.slice(0, -1)} /> : undefined}
        meta={listing ? `${count(listing.folders.length)} ${listing.folders.length === 1 ? 'album' : 'albums'}` : <TextSkeleton width={70} />}
      />
      {error ? (
        <div class="state">
          <p>Couldn't load albums from the sharing device.</p>
          <button class="btn" onClick={() => setAttempt((a) => a + 1)}>
            Try again
          </button>
        </div>
      ) : !listing ? (
        <FolderSkeleton />
      ) : listing.folders.length === 0 ? (
        <div class="state">
          <p class="muted">No albums here.</p>
        </div>
      ) : (
        <ul class="folders">
          {listing.folders.map((f) => (
            <li key={f.id}>
              <a class="folder" href={f.kind === 'folder' ? href({ page: 'folders', parent: f.id }) : href({ page: 'album', id: f.id })}>
                <div class={`folder-cover ${f.kind === 'folder' ? 'is-folder' : ''}`}>
                  {f.coverId ? (
                    <LazyImg src={urls.thumb(f.coverId, f.coverVersion, 300)} />
                  ) : (
                    <span class="folder-icon">
                      <Icon name={f.kind === 'folder' ? 'folder' : 'album'} size={36} />
                    </span>
                  )}
                </div>
                <span class="folder-name">{f.name}</span>
                <span class="folder-meta">
                  {f.kind === 'folder' ? `${count(f.count)} ${f.count === 1 ? 'album' : 'albums'}` : f.count === 0 ? 'Empty' : `${count(f.count)} ${f.count === 1 ? 'item' : 'items'}`}
                </span>
              </a>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}

/** Albums › Trips: links to the ancestors of the current page. */
export function Breadcrumbs({ path }: { path: Crumb[] }) {
  return (
    <nav class="crumbs" aria-label="Breadcrumb">
      <a href={href({ page: 'folders', parent: null })}>Albums</a>
      {path.map((c) => (
        <span key={c.id}>
          <span class="sep" aria-hidden="true">
            /
          </span>
          <a href={href({ page: 'folders', parent: c.id })}>{c.name}</a>
        </span>
      ))}
    </nav>
  )
}
