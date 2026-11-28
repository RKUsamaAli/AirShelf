import { Mark } from './Icon'

/**
 * Loading placeholders shaped like the content they stand for, so the page
 * doesn't jump when it arrives. They shimmer softly (not with reduced motion).
 */

/** The app's splash: the same markup index.html shows before the code loads. */
export function Splash() {
  return (
    <div class="splash" role="status" aria-label="Loading Gallerybeam">
      <Mark size={64} />
      <div>
        Gallery<span class="splash-beam">beam</span>
      </div>
      <div class="splash-line" />
    </div>
  )
}

/** A grid of square tiles while the first page of photos loads. */
export function GridSkeleton({ count = 24 }: { count?: number }) {
  return (
    <div class="skeleton-grid" aria-label="Loading photos" role="status">
      {Array.from({ length: count }, (_, i) => (
        <span key={i} class="skeleton" style={`animation-delay:${(i % 8) * 60}ms`} />
      ))}
    </div>
  )
}

/** Album cards while albums load. */
export function FolderSkeleton({ count = 8 }: { count?: number }) {
  return (
    <ul class="folders" aria-label="Loading albums" role="status">
      {Array.from({ length: count }, (_, i) => (
        <li key={i} class="folder-skeleton">
          <span class="skeleton skeleton-cover" />
          <span class="skeleton skeleton-line" style="width:70%" />
          <span class="skeleton skeleton-line short" style="width:40%" />
        </li>
      ))}
    </ul>
  )
}

/** Rows while saved items load. */
export function ListSkeleton({ count = 3 }: { count?: number }) {
  return (
    <ul class="saved" aria-label="Loading" role="status">
      {Array.from({ length: count }, (_, i) => (
        <li key={i}>
          <span class="skeleton skeleton-thumb" />
          <div class="saved-meta">
            <span class="skeleton skeleton-line" style="width:55%" />
            <span class="skeleton skeleton-line short" style="width:35%" />
          </div>
        </li>
      ))}
    </ul>
  )
}

/** A short bar in place of text, e.g. the photo count under a title. */
export function TextSkeleton({ width = 90 }: { width?: number }) {
  return <span class="skeleton skeleton-text" style={`width:${width}px`} aria-hidden="true" />
}
