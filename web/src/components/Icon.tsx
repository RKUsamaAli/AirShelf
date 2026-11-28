const paths: Record<string, string> = {
  close: 'M6 6l12 12M18 6L6 18',
  left: 'M15 5l-7 7 7 7',
  right: 'M9 5l7 7-7 7',
  download: 'M12 4v11m0 0l-4.5-4.5M12 15l4.5-4.5M5 19h14',
  save: 'M12 3v10m0 0l-4-4m4 4l4-4M4 15v3a2 2 0 002 2h12a2 2 0 002-2v-3',
  check: 'M5 12.5l4.5 4.5L19 7',
  folder: 'M3 7a2 2 0 012-2h4l2 2h8a2 2 0 012 2v8a2 2 0 01-2 2H5a2 2 0 01-2-2z',
  album: 'M4 5h16v14H4zM4 15l4-4 4 4 3-3 5 5',
  trash: 'M5 7h14M10 7V5h4v2m-7 0l1 12h8l1-12',
  wifi: 'M2 9a15 15 0 0120 0M5 12.5a10 10 0 0114 0M8.5 16a5 5 0 017 0M12 19.5h.01',
  play: 'M8 5v14l11-7z',
  lock: 'M7 11V8a5 5 0 0110 0v3M5 11h14v9H5z',
}

export function Icon({ name, size = 22 }: { name: keyof typeof paths | string; size?: number }) {
  const fill = name === 'play'
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" aria-hidden="true" fill={fill ? 'currentColor' : 'none'}
      stroke={fill ? 'none' : 'currentColor'} stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
      <path d={paths[name] ?? ''} />
    </svg>
  )
}
