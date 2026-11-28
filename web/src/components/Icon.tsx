// Stroke icons drawn on a 24 px grid, 1.75 px lines, to match system UI.
const paths: Record<string, string> = {
  close: 'M6 6l12 12M18 6L6 18',
  left: 'M15 5l-7 7 7 7',
  right: 'M9 5l7 7-7 7',
  download: 'M12 4v11m0 0l-4.5-4.5M12 15l4.5-4.5M5 19h14',
  save: 'M12 3v10m0 0l-4-4m4 4l4-4M4 15v3a2 2 0 002 2h12a2 2 0 002-2v-3',
  check: 'M5 12.5l4.5 4.5L19 7',
  folder: 'M3.5 7.5a2 2 0 012-2h3.6l2 2h7.4a2 2 0 012 2v7.5a2 2 0 01-2 2h-13a2 2 0 01-2-2z',
  album: 'M4 6.5A2.5 2.5 0 016.5 4h11A2.5 2.5 0 0120 6.5v11a2.5 2.5 0 01-2.5 2.5h-11A2.5 2.5 0 014 17.5zM4 15.5l4.2-4.2a1 1 0 011.4 0L14 15.7m-1.5-1.5l2.2-2.2a1 1 0 011.4 0L20 15.9M15 8.5h.01',
  photos: 'M4 6.5A2.5 2.5 0 016.5 4h11A2.5 2.5 0 0120 6.5v11a2.5 2.5 0 01-2.5 2.5h-11A2.5 2.5 0 014 17.5zM4 15.5l4.2-4.2a1 1 0 011.4 0L14 15.7m-1.5-1.5l2.2-2.2a1 1 0 011.4 0L20 15.9M15 8.5h.01',
  videos: 'M4 7.5A2.5 2.5 0 016.5 5h8A2.5 2.5 0 0117 7.5v9a2.5 2.5 0 01-2.5 2.5h-8A2.5 2.5 0 014 16.5zM17 10.5l3.4-2.1a.4.4 0 01.6.35v6.5a.4.4 0 01-.6.35L17 13.5',
  albums: 'M7 4h12a1 1 0 011 1v12M4 8a1 1 0 011-1h11a1 1 0 011 1v11a1 1 0 01-1 1H5a1 1 0 01-1-1z',
  offline: 'M12 3.5v9m0 0l-3.5-3.5m3.5 3.5l3.5-3.5M5 14.5v2.5A2.5 2.5 0 007.5 19.5h9A2.5 2.5 0 0019 17v-2.5',
  trash: 'M5 7h14M10 7V5h4v2m-7 0l1 12h8l1-12',
  wifi: 'M2 9a15 15 0 0120 0M5 12.5a10 10 0 0114 0M8.5 16a5 5 0 017 0M12 19.5h.01',
  play: 'M8 5v14l11-7z',
  lock: 'M7 11V8a5 5 0 0110 0v3M5.5 11h13v9h-13z',
  sun: 'M12 4V2.5M12 21.5V20M4 12H2.5M21.5 12H20M6.3 6.3L5.2 5.2M18.8 18.8l-1.1-1.1M6.3 17.7l-1.1 1.1M18.8 5.2l-1.1 1.1M16 12a4 4 0 11-8 0 4 4 0 018 0z',
  moon: 'M20 14.5A8 8 0 019.5 4a8 8 0 1010.5 10.5z',
  system: 'M3.5 5.5a1.5 1.5 0 011.5-1.5h14a1.5 1.5 0 011.5 1.5v9a1.5 1.5 0 01-1.5 1.5H5a1.5 1.5 0 01-1.5-1.5zM9 20h6M12 16v4',
  menu: 'M4 7h16M4 12h16M4 17h16',
  phone: 'M8 3h8a1.5 1.5 0 011.5 1.5v15A1.5 1.5 0 0116 21H8a1.5 1.5 0 01-1.5-1.5v-15A1.5 1.5 0 018 3zM11 18h2',
  share: 'M12 13a1.5 1.5 0 100-3 1.5 1.5 0 000 3zM8.5 15.5a5 5 0 010-7M15.5 8.5a5 5 0 010 7M5.6 18.4a9 9 0 010-12.8M18.4 5.6a9 9 0 010 12.8',
  info: 'M12 21a9 9 0 100-18 9 9 0 000 18zM12 11v5M12 8h.01',
}

export function Icon({ name, size = 20 }: { name: keyof typeof paths | string; size?: number }) {
  const fill = name === 'play'
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      aria-hidden="true"
      fill={fill ? 'currentColor' : 'none'}
      stroke={fill ? 'none' : 'currentColor'}
      stroke-width="1.75"
      stroke-linecap="round"
      stroke-linejoin="round"
    >
      <path d={paths[name] ?? ''} />
    </svg>
  )
}

/** The two-tone wordmark: "Gallery" in the text colour, "beam" in brand violet. */
export function Wordmark() {
  return (
    <span class="wordmark" aria-label="Gallerybeam">
      <span>Gallery</span>
      <span class="wordmark-beam">beam</span>
    </span>
  )
}

/** Gallerybeam's mark: a photo grid with one tile beaming out. Brand colours in every theme. */
export function Mark({ size = 28 }: { size?: number }) {
  return (
    <svg width={size} height={size} viewBox="0 0 64 64" aria-hidden="true" class="mark">
      <rect width="64" height="64" rx="14" fill="#5B3FD9" />
      <rect x="11" y="26" width="13" height="13" rx="3" fill="#fff" />
      <rect x="11" y="42" width="13" height="13" rx="3" fill="#fff" />
      <rect x="27" y="42" width="13" height="13" rx="3" fill="#fff" />
      <rect x="27" y="26" width="13" height="13" rx="3" fill="none" stroke="#fff" stroke-opacity=".4" stroke-width="2" stroke-dasharray="3 3" />
      <path d="M33 26 L38 21" stroke="#5EF0C8" stroke-width="3" stroke-linecap="round" />
      <path d="M38.5 31.5 L43 27" stroke="#5EF0C8" stroke-opacity=".6" stroke-width="3" stroke-linecap="round" />
      <rect x="40" y="9" width="15" height="15" rx="3.5" fill="#5EF0C8" />
    </svg>
  )
}
