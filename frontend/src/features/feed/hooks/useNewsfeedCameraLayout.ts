import { useSyncExternalStore } from 'react'
import { isDesktopBuild } from '../../../platform/desktop'

// Match the app's mobile breakpoint and require a touch-first primary pointer.
// A narrow desktop browser or Electron window must not open the webcam.
const query = '(max-width: 760px) and (pointer: coarse)'
function subscribe(notify: () => void) {
  const media = typeof window !== 'undefined' && window.matchMedia?.(query)
  if (!media || isDesktopBuild) return () => {}
  media.addEventListener('change', notify)
  return () => media.removeEventListener('change', notify)
}
function snapshot() {
  return !isDesktopBuild && typeof window !== 'undefined' && Boolean(window.matchMedia?.(query).matches)
}
export function useNewsfeedCameraLayout() {
  return useSyncExternalStore(subscribe, snapshot, () => false)
}
