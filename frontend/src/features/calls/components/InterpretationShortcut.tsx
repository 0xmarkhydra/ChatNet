import { useEffect, useRef, useState, type PointerEvent } from 'react'
import { Languages } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'

type Position = { x: number; y: number }
type Drag = { pointer: number; startX: number; startY: number; origin: Position; moved: boolean }
const SIZE = 44
const EDGE = 12

function clampPosition(pos: Position): Position {
  const viewport = window.visualViewport
  const width = viewport?.width ?? window.innerWidth
  const height = viewport?.height ?? window.innerHeight
  const left = viewport?.offsetLeft ?? 0
  const top = viewport?.offsetTop ?? 0
  const dock = document.querySelector('.bottom-navigation')?.getBoundingClientRect()
  const bottom = dock && dock.height > 0 && dock.top > top + SIZE ? Math.min(top + height - EDGE, dock.top - EDGE) : top + height - EDGE
  const header = document.querySelector('.chatnet-appbar')?.getBoundingClientRect()
  const minY = header && header.height > 0 ? Math.max(top + EDGE, Math.min(header.bottom + EDGE, bottom - SIZE)) : top + EDGE
  return { x: Math.max(left + EDGE, Math.min(pos.x, left + width - SIZE - EDGE)), y: Math.max(minY, Math.min(pos.y, bottom - SIZE)) }
}

export default function InterpretationShortcut({ onOpen, position, onPosition }: { onOpen: () => void; position: Position | null; onPosition: (position: Position) => void }) {
  const t = useUiTranslation()
  const drag = useRef<Drag | null>(null)
  const suppressClick = useRef(false)
  const [dragging, setDragging] = useState(false)
  useEffect(() => {
    const resize = () => {
      if (!position) return
      const next = clampPosition(position)
      if (next.x !== position.x || next.y !== position.y) onPosition(next)
    }
    // The shortcut can have been hidden while the device rotated.
    resize()
    window.addEventListener('resize', resize)
    window.visualViewport?.addEventListener('resize', resize)
    window.visualViewport?.addEventListener('scroll', resize)
    return () => {
      window.removeEventListener('resize', resize)
      window.visualViewport?.removeEventListener('resize', resize)
      window.visualViewport?.removeEventListener('scroll', resize)
    }
  }, [position, onPosition])

  function down(event: PointerEvent<HTMLButtonElement>) {
    if (!event.isPrimary || event.button !== 0) return
    suppressClick.current = false
    const rect = event.currentTarget.getBoundingClientRect()
    drag.current = { pointer: event.pointerId, startX: event.clientX, startY: event.clientY, origin: { x: rect.left, y: rect.top }, moved: false }
    // Touch has implicit pointer capture. Capturing the button explicitly can
    // retarget a tap on its icon and suppress the native click after dragging.
    if (event.pointerType !== 'touch') event.currentTarget.setPointerCapture?.(event.pointerId)
  }
  function move(event: PointerEvent<HTMLButtonElement>) {
    const state = drag.current
    if (!state || event.pointerId !== state.pointer) return
    const dx = event.clientX - state.startX, dy = event.clientY - state.startY
    if (!state.moved && Math.hypot(dx,dy) < 6) return
    state.moved = true
    suppressClick.current = true
    setDragging(true)
    onPosition(clampPosition({ x: state.origin.x + dx, y: state.origin.y + dy }))
  }
  function end(event: PointerEvent<HTMLButtonElement>) {
    if (drag.current?.pointer !== event.pointerId) return
    const touchTap = event.pointerType === 'touch' && event.type === 'pointerup' && !drag.current.moved
    suppressClick.current = drag.current.moved || event.type === 'pointercancel' || touchTap
    drag.current = null
    setDragging(false)
    if (event.currentTarget.hasPointerCapture?.(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId)
    // A touch tap may finish without a synthesized click after pointer capture.
    // Open only on a completed, non-drag gesture; keep native keyboard/mouse activation.
    if (touchTap) {
      event.preventDefault()
      onOpen()
    }
  }

  return <button type="button" aria-label={t('calls.ambientTab')} aria-haspopup="dialog"
    data-testid="global-interpretation-shortcut" data-dragging={dragging} data-label-side={position && position.x < 140 ? 'right' : 'left'}
    style={position ? { left: position.x, top: position.y, right: 'auto', bottom: 'auto' } : undefined}
    className="interpretation-shortcut fixed z-(--soco-z-interpretation-shortcut) grid size-11 place-items-center rounded-full border border-primary/20 bg-primary text-primary-foreground shadow-lg outline-none focus-visible:ring-2 focus-visible:ring-primary focus-visible:ring-offset-2 right-[max(16px,env(safe-area-inset-right))] bottom-[max(24px,env(safe-area-inset-bottom))] app-mobile:bottom-[calc(var(--bottom-nav-space,80px)+16px)]"
    onPointerDown={down} onPointerMove={move} onPointerUp={end} onPointerCancel={end} onLostPointerCapture={end}
    onClick={event => { if (event.detail !== 0 && suppressClick.current) { suppressClick.current = false; return } onOpen() }}>
    <Languages size={22} aria-hidden="true" className="pointer-events-none" />
    <span className="interpretation-shortcut-label" aria-hidden="true">{t('calls.ambientTab')}</span>
  </button>
}