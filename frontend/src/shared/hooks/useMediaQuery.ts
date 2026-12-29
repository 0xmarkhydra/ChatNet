import { useCallback, useSyncExternalStore } from 'react'

/** Same breakpoint as the Tailwind `app-desktop:` variant (styles/tailwind.css). */
export const DESKTOP_QUERY = '(min-width: 761px)'

/** Whether a media query matches now, kept up to date. False where matchMedia is missing (tests, old browsers). */
export function useMediaQuery(query: string): boolean {
  const subscribe = useCallback((listener: () => void) => {
    if (typeof window.matchMedia !== 'function') return () => undefined
    const list = window.matchMedia(query)
    list.addEventListener?.('change', listener)
    return () => list.removeEventListener?.('change', listener)
  }, [query])
  return useSyncExternalStore(subscribe,
    () => typeof window.matchMedia === 'function' && window.matchMedia(query).matches,
    () => false)
}
