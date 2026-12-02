import { useCallback, useEffect, useLayoutEffect, useRef, useState, type RefObject } from 'react'

/** Owns vertical dismissal independently of native horizontal slide scrolling. */
export function useDragToDismiss(dialog: RefObject<HTMLDivElement | null>, enabled: boolean, portalContainer: HTMLElement | null, onClose: () => void) {
  const [dismissOffset, setDismissOffset] = useState(0)
  const [dismissHeight, setDismissHeight] = useState(800)
  const [dismissAnimating, setDismissAnimating] = useState(false)
  const dismissOffsetRef = useRef(0)
  const dismissClosing = useRef(false)
  const dismissTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  const closeRef = useRef(onClose)
  useLayoutEffect(() => { closeRef.current = onClose }, [onClose])
  useEffect(() => () => clearTimeout(dismissTimer.current), [])

  const updateDismiss = useCallback((offset: number, height: number) => {
    if (dismissClosing.current) return
    clearTimeout(dismissTimer.current)
    const distance = Math.max(0, offset)
    dismissOffsetRef.current = distance
    setDismissAnimating(false)
    setDismissHeight(Math.max(1, height))
    setDismissOffset(distance)
  }, [])

  const settleDismiss = useCallback((height: number) => {
    if (dismissClosing.current) return
    clearTimeout(dismissTimer.current)
    const threshold = Math.min(180, height * 0.23)
    const close = dismissOffsetRef.current >= threshold
    dismissClosing.current = close
    setDismissAnimating(true)
    dismissOffsetRef.current = 0
    setDismissHeight(Math.max(1, height))
    setDismissOffset(close ? height : 0)
    if (close) dismissTimer.current = setTimeout(() => closeRef.current(), 260)
  }, [])

  useEffect(() => {
    const element = dialog.current
    if (!enabled || !element) return
    let axis: 'x' | 'y' | null = null
    let previousAt = -Infinity
    let pendingX = 0
    let pendingY = 0
    let settleTimer: ReturnType<typeof setTimeout> | undefined
    const wheel = (event: WheelEvent) => {
      if (event.ctrlKey || event.shiftKey || (event.target instanceof Element && event.target.closest('video'))) return
      const now = performance.now()
      if (now - previousAt > 140) { axis = null; pendingX = 0; pendingY = 0 }
      previousAt = now
      if (dismissClosing.current) { event.preventDefault(); return }
      if (!axis) {
        pendingX += event.deltaX
        pendingY += event.deltaY
        if (Math.abs(pendingY) >= 6 && Math.abs(pendingY) > Math.abs(pendingX) * 1.2) axis = 'y'
        else if (Math.abs(pendingX) >= 8 && Math.abs(pendingX) > Math.abs(pendingY)) axis = 'x'
      }
      // A tiny horizontal event at gesture start must not permanently mask a deliberate vertical pull.
      if (axis === 'x' && Math.abs(event.deltaY) >= 12 && Math.abs(event.deltaY) > Math.abs(event.deltaX) * 3 && event.deltaY < 0) axis = 'y'
      // Horizontal gestures stay entirely native.
      if (axis !== 'y') return
      if (dismissOffsetRef.current === 0 && event.deltaY >= 0) return
      event.preventDefault()
      const height = element.clientHeight || window.innerHeight
      const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? height : 1
      updateDismiss(Math.min(height, dismissOffsetRef.current - event.deltaY * unit * 0.85), height)
      clearTimeout(settleTimer)
      if (dismissOffsetRef.current >= Math.min(180, height * 0.23)) {
        settleDismiss(height)
        return
      }
      settleTimer = setTimeout(() => settleDismiss(height), 180)
    }
    element.addEventListener('wheel', wheel, { passive: false, capture: true })
    return () => { clearTimeout(settleTimer); element.removeEventListener('wheel', wheel, true) }
  }, [enabled, dialog, portalContainer, updateDismiss, settleDismiss])

  return { dismissOffset, dismissHeight, dismissAnimating, updateDismiss, settleDismiss }
}