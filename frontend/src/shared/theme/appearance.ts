import { useCallback, useEffect, useState } from 'react'

/** What the reader picked in Settings → Appearance. */
export type Appearance = 'system' | 'light' | 'dark'
export type ResolvedTheme = 'light' | 'dark'

export const APPEARANCE_KEY = 'sovo-appearance'
const DARK_QUERY = '(prefers-color-scheme: dark)'
const CHANGE_EVENT = 'sovo-appearance-change'

/** Browser bar colours matching --sovo-surface in each theme. */
const THEME_COLOR: Record<ResolvedTheme, string> = { light: '#ffffff', dark: '#121b30' }

export function readAppearance(): Appearance {
  try {
    const saved = localStorage.getItem(APPEARANCE_KEY)
    return saved === 'light' || saved === 'dark' ? saved : 'system'
  } catch {
    return 'system'
  }
}

export function systemPrefersDark(): boolean {
  return typeof window !== 'undefined' && typeof window.matchMedia === 'function'
    ? window.matchMedia(DARK_QUERY).matches
    : false
}

export function resolveAppearance(appearance: Appearance, prefersDark = systemPrefersDark()): ResolvedTheme {
  if (appearance === 'system') return prefersDark ? 'dark' : 'light'
  return appearance
}

/** Sets data-theme on <html> (the tokens switch on it) and the browser bar colour. */
export function applyAppearance(appearance: Appearance = readAppearance()): ResolvedTheme {
  const theme = resolveAppearance(appearance)
  const root = document.documentElement
  if (root.dataset.theme !== theme) root.dataset.theme = theme
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', THEME_COLOR[theme])
  return theme
}

export function saveAppearance(appearance: Appearance) {
  try {
    if (appearance === 'system') localStorage.removeItem(APPEARANCE_KEY)
    else localStorage.setItem(APPEARANCE_KEY, appearance)
  } catch {
    // Private mode: the choice lasts for this page only.
  }
  applyAppearance(appearance)
  window.dispatchEvent(new CustomEvent(CHANGE_EVENT))
}

/**
 * Keeps the page in step with the saved choice: follows the system while set
 * to "system", and picks up a change made in another tab. Call once at start.
 */
export function watchAppearance(): () => void {
  applyAppearance()
  const media = typeof window.matchMedia === 'function' ? window.matchMedia(DARK_QUERY) : null
  const onSystem = () => {
    if (readAppearance() === 'system') applyAppearance('system')
  }
  const onStorage = (event: StorageEvent) => {
    if (event.key === APPEARANCE_KEY) applyAppearance()
  }
  media?.addEventListener('change', onSystem)
  window.addEventListener('storage', onStorage)
  return () => {
    media?.removeEventListener('change', onSystem)
    window.removeEventListener('storage', onStorage)
  }
}

/** The saved appearance and a setter, for the settings picker. */
export function useAppearance(): [Appearance, (next: Appearance) => void] {
  const [appearance, setAppearance] = useState<Appearance>(readAppearance)
  useEffect(() => {
    const sync = () => setAppearance(readAppearance())
    window.addEventListener(CHANGE_EVENT, sync)
    window.addEventListener('storage', sync)
    return () => {
      window.removeEventListener(CHANGE_EVENT, sync)
      window.removeEventListener('storage', sync)
    }
  }, [])
  const update = useCallback((next: Appearance) => {
    saveAppearance(next)
    setAppearance(next)
  }, [])
  return [appearance, update]
}
