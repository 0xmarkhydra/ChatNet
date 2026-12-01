import { useEffect, useRef, useState, type PointerEvent, type MouseEvent } from 'react'

/** Mouse-only free scrolling; native touch and trackpad scrolling stay intact. */
export function useMomentumScroll(enabled: boolean) {
  const drag = useRef<{ id: number; x: number; left: number; moved: boolean; samples: { x: number; time: number }[] } | null>(null)
  const suppressClick = useRef(false)
  const glideFrame = useRef<number | null>(null)
  useEffect(() => () => { if (glideFrame.current !== null) cancelAnimationFrame(glideFrame.current) }, [])
  const [dragging, setDragging] = useState(false)

  function stopGlide() {
    if (glideFrame.current !== null) cancelAnimationFrame(glideFrame.current)
    glideFrame.current = null
  }

  function glide(element: HTMLDivElement, initialVelocity: number) {
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
    let velocity = Math.max(-4, Math.min(4, initialVelocity))
    if (Math.abs(velocity) < 0.035) return
    let previous = performance.now()
    let position = element.scrollLeft
    const decay = 0.0055
    const tick = (now: number) => {
      if (!element.isConnected) { glideFrame.current = null; return }
      const dt = Math.min(50, Math.max(0, now - previous))
      previous = now
      const friction = Math.exp(-decay * dt)
      position += velocity * (1 - friction) / decay
      velocity *= friction
      const max = Math.max(0, element.scrollWidth - element.clientWidth)
      position = Math.max(0, Math.min(max, position))
      element.scrollLeft = position
      if (position === 0 || position === max || Math.abs(velocity) < 0.025) {
        glideFrame.current = null
        return
      }
      glideFrame.current = requestAnimationFrame(tick)
    }
    glideFrame.current = requestAnimationFrame(tick)
  }

  function startDrag(event: PointerEvent<HTMLDivElement>) {
    if (!enabled || event.pointerType !== 'mouse' || event.button !== 0) return
    stopGlide()
    suppressClick.current = false
    if (event.target instanceof Element && event.target.closest('video,audio,a,[data-no-drag]')) return
    const element = event.currentTarget
    drag.current = { id: event.pointerId, x: event.clientX, left: element.scrollLeft, moved: false, samples: [{ x: event.clientX, time: performance.now() }] }
  }

  function moveDrag(event: PointerEvent<HTMLDivElement>) {
    const state = drag.current
    if (!state || state.id !== event.pointerId || event.buttons !== 1) return
    const dx = event.clientX - state.x
    if (!state.moved && Math.abs(dx) < 4) return
    if (!state.moved) {
      state.moved = true
      suppressClick.current = true
      event.currentTarget.setPointerCapture(event.pointerId)
      setDragging(true)
    }
    event.preventDefault()
    event.currentTarget.scrollLeft = state.left - dx
    const time = performance.now()
    state.samples.push({ x: event.clientX, time })
    state.samples = state.samples.filter(sample => time - sample.time <= 100)
  }

  function finishDrag(event: PointerEvent<HTMLDivElement>) {
    const state = drag.current
    if (!state || state.id !== event.pointerId) return
    drag.current = null
    if (!state.moved) return
    setDragging(false)
    if (event.type !== 'pointerup') return
    const time = performance.now()
    const last = state.samples.at(-1)
    const first = state.samples.find(sample => time - sample.time <= 100)
    if (!first || !last || time - last.time > 75 || time - first.time < 8) return
    glide(event.currentTarget, (first.x - event.clientX) / (time - first.time))
  }


  function suppressDraggedClick(event: MouseEvent<HTMLDivElement>) {
    if (!suppressClick.current || event.detail === 0) return
    suppressClick.current = false
    event.preventDefault()
    event.stopPropagation()
  }

  return {
    dragging,
    handlers: enabled ? {
      onPointerDown: startDrag,
      onPointerMove: moveDrag,
      onPointerUp: finishDrag,
      onPointerCancel: finishDrag,
      onLostPointerCapture: finishDrag,
      onWheel: stopGlide,
      onClickCapture: suppressDraggedClick,
    } : {},
  }
}
