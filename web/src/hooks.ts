import { useCallback, useState } from 'preact/hooks'

/** Returns a function that re-renders the component. */
export function useForceUpdate(): () => void {
  const [, set] = useState(0)
  return useCallback(() => set((n) => n + 1), [])
}
