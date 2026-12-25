import { useCallback, useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react'
import { ChevronLeft, ChevronRight } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'
import { axisAngle, CLOSED, easeInOut, leafCount, leafPose, pageAfter, tumble, turnedLeaves, type Quaternion } from '../utils/passportTurn'
import { lightVariables, paperShade } from '../utils/passportLight'
import { PassportFoliage, PassportMat } from './PassportDesk'

const STRIPS = 12
const SPREAD_MIN = 740
const TURN_MS = 1000
const TAB_LEAF = 1
const REST: Quaternion = [0, 0, 0, 1]
const FACE_DOWN: Quaternion = [0, 1, 0, 0]

type Leaf = { front: ReactNode; back: ReactNode; rigid: boolean; lining?: ReactNode }
/** The two cover boards. Nothing is printed on their inner side, the lining. */
type Covers = { front: ReactNode; back: ReactNode; lining: ReactNode }
/** Something that sticks out of the first page, so it stays visible from the other pages. */
type Tab = { front: ReactNode; back: ReactNode }
/** How a cover reflects the lamp: opacity of the reflection and its radius as a share of the width. */
export type Gloss = { strength: number; radius: number }
type Drag = { id: number; x: number; y: number; lastX: number; lastY: number; time: number; speed: number; mode: 'idle' | 'tumble' | 'turn'; from: number }

const setLight = (node: HTMLElement, attitude: Quaternion) =>
  Object.entries(lightVariables(attitude)).forEach(([name, value]) => node.style.setProperty(name, value))

function buildLeaves(pages: ReactNode[], covers: Covers, blank: ReactNode, spread: boolean, tab: Tab): Leaf[] {
  const count = leafCount(pages.length, spread)
  return Array.from({ length: count }, (_, i) => {
    if (i === 0) return { front: covers.front, back: covers.lining, lining: covers.lining, rigid: true }
    if (i === count - 1) return { front: covers.lining, back: covers.back, lining: covers.lining, rigid: true }
    const reverse = spread ? pages[i * 2 - 1] : blank
    return { front: pages[spread ? i * 2 - 2 : i - 1], back: i === TAB_LEAF ? <>{tab.back}{reverse}</> : reverse, rigid: false }
  })
}

const SIDE_LIGHT = {
  right: 'brightness-[calc(1-var(--right-dim,0)*.55+var(--right-lit,0)*.2)]',
  left: 'brightness-[calc(1-var(--left-dim,0)*.55+var(--left-lit,0)*.2)]',
  top: 'brightness-[calc(1-var(--top-dim,0)*.55+var(--top-lit,0)*.2)]',
  bottom: 'brightness-[calc(1-var(--bottom-dim,0)*.55+var(--bottom-lit,0)*.2)]',
}

/** Light on a cover: its shade by angle and the lamp's reflection, which slides over the surface as the book turns. */
function CoverLight({ side, gloss }: { side: 'front' | 'back'; gloss?: Gloss }) {
  const values = { '--dim': `var(--${side}-dim,0)`, '--lit': `var(--${side}-lit,0)`, '--gloss': gloss?.strength, '--reach': `calc(var(--page-w)*${gloss?.radius ?? 0})`, '--at': `var(--${side}-x,0%) var(--${side}-y,0%)` } as CSSProperties
  return <div aria-hidden="true" style={values} className={cn('pointer-events-none absolute inset-0 overflow-hidden', side === 'front' ? 'rounded-r-ui-lg' : 'rounded-l-ui-lg')}>
    <div className="absolute inset-0 bg-slate-950 opacity-[calc(var(--dim)*.62)]" />
    <div className="absolute inset-0 bg-white opacity-[calc(var(--lit)*.14)]" />
    {gloss && <div className="absolute inset-0 opacity-(--gloss) bg-[radial-gradient(circle_var(--reach)_at_var(--at),white,rgb(255_255_255/.5)_30%,rgb(255_255_255/.14)_65%,transparent)]" />}
  </div>
}

/** A cover board: stacked sheets give the rounded corners depth, and flat edges close the gaps between them. */
function Board({ left, className }: { left: boolean; className?: string }) {
  const edge = 'absolute bg-(--cover-edge)'
  return <div aria-hidden="true" className={cn('pointer-events-none absolute inset-0 transform-3d', className)}>
    {[1, 2, 3, 4].map(depth => <div key={depth} style={{ '--z': `${depth}px` } as CSSProperties} className={cn(edge, 'inset-0 [transform:translateZ(var(--z))]', left ? 'rounded-l-ui-lg' : 'rounded-r-ui-lg')} />)}
    <div className={cn(edge, 'w-[5px]', left ? 'inset-y-2.5 left-0 origin-left [transform:rotateY(-90deg)]' : 'inset-y-2.5 right-0 origin-right [transform:rotateY(90deg)]', left ? SIDE_LIGHT.left : SIDE_LIGHT.right)} />
    <div className={cn(edge, SIDE_LIGHT.top, 'top-0 h-[5px] origin-top [transform:rotateX(90deg)]', left ? 'left-2.5 right-0' : 'left-0 right-2.5')} />
    <div className={cn(edge, SIDE_LIGHT.bottom, 'bottom-0 h-[5px] origin-bottom [transform:rotateX(-90deg)]', left ? 'left-2.5 right-0' : 'left-0 right-2.5')} />
  </div>
}

/** One slice of a turning page. Each slice carries the next, so equal small angles make a smooth curve. */
function Strip({ leaf, index, count, gloss }: { leaf: Leaf; index: number; count: number; gloss: Gloss }) {
  const slice = { '--i': index, '--n': count } as CSSProperties
  const edge = index === count - 1
  return <div style={slice} className={cn('absolute inset-y-0 w-[calc(var(--page-w)/var(--n))] origin-left transform-3d',
    index === 0 ? 'left-0 [transform:rotateY(var(--spine))_translateZ(var(--sink))]' : 'left-full [transform:rotateY(var(--bend))]')}>
    {leaf.rigid && <Board left={false} />}
    {([['front', leaf.front, index], ['back', leaf.back, count - 1 - index]] as const).map(([side, content, offset]) =>
      <div key={side} className={cn('absolute inset-y-0 left-0 w-[calc(100%+.6px)] backface-hidden', side === 'back' ? 'transform-[rotateY(180deg)]' : leaf.rigid && '[transform:translateZ(5px)]',
        edge ? side === 'front' ? '[clip-path:inset(-40px_-40px_-40px_0)]' : '[clip-path:inset(-40px_0_-40px_-40px)]' : '[clip-path:inset(-40px_0)]')}>
        <div style={{ '--offset': offset } as CSSProperties} className="absolute inset-y-0 left-[calc(var(--offset)*var(--page-w)/var(--n)*-1)] w-(--page-w)" data-side={side === 'front' ? 'right' : 'left'}>{content}</div>
        {leaf.rigid ? <CoverLight side={side} gloss={content === leaf.lining ? undefined : gloss} />
          : <div style={{ '--from': `var(--${side}-${side === 'front' ? index : index + 1})`, '--to': `var(--${side}-${side === 'front' ? index + 1 : index})` } as CSSProperties}
            className="absolute inset-0 bg-linear-to-r from-[rgb(2_6_23/var(--from))] to-[rgb(2_6_23/var(--to))]" />}
      </div>)}
    {!edge && <Strip leaf={leaf} index={index + 1} count={count} gloss={gloss} />}
  </div>
}

/** The closed book: a box that can be turned freely by dragging. */
function ClosedBook({ front, back, tab, gloss, onOpen, label }: { front: ReactNode; back: ReactNode; tab: Tab; gloss: Gloss; onOpen: () => void; label: string }) {
  const paper = 'absolute bg-[repeating-linear-gradient(var(--grain),var(--color-slate-50)_0_1px,var(--color-slate-300)_1px_2px)]'
  return <div className="absolute inset-y-0 left-1/2 w-(--page-w) transform-3d">
    <div className="absolute inset-0 origin-[50%_50%_-11px] transform-3d [transform:rotate3d(var(--tumble,0,1,0,0deg))]">
      <button type="button" aria-label={label} onClick={onOpen} className="absolute inset-0 cursor-grab rounded-ui-lg border-0 shadow-[0_18px_44px_-8px_rgb(2_6_23/.55)] bg-transparent p-0 text-start backface-hidden active:cursor-grabbing focus-visible:outline-3 focus-visible:outline-offset-4 focus-visible:outline-white">
        {front}<CoverLight side="front" gloss={gloss} />
      </button>
      <div aria-hidden="true" className="absolute inset-0 backface-hidden [transform:translateZ(-22px)_rotateY(180deg)]">{back}<CoverLight side="back" gloss={gloss} /></div>
      <div data-side="right" className="pointer-events-none absolute inset-0 backface-hidden [transform:translateZ(-6px)]">{tab.front}</div>
      <div data-side="left" className="pointer-events-none absolute inset-0 backface-hidden [transform:translateZ(-6px)_rotateY(180deg)]">{tab.back}</div>
      <Board left={false} className="[transform:translateZ(-5px)]" />
      <Board left={false} className="[transform:translateZ(-22px)]" />
      <div aria-hidden="true" className={cn(paper, SIDE_LIGHT.right, 'inset-y-1.5 w-3 [--grain:90deg] right-1 origin-right [transform:translateZ(-5px)_rotateY(-90deg)]')} />
      <div aria-hidden="true" className={cn('absolute inset-y-0 w-5.5 bg-(--cover-edge) left-0 origin-left [transform:rotateY(90deg)]', SIDE_LIGHT.left)} />
      <div aria-hidden="true" className={cn(paper, SIDE_LIGHT.top, 'inset-x-1 top-1 h-3 origin-top [--grain:0deg] [transform:translateZ(-5px)_rotateX(-90deg)]')} />
      <div aria-hidden="true" className={cn(paper, SIDE_LIGHT.bottom, 'inset-x-1 bottom-1 h-3 origin-bottom [--grain:0deg] [transform:translateZ(-5px)_rotateX(90deg)]')} />
    </div>
  </div>
}

/**
 * A passport that opens, turns its pages and closes in 3D.
 * Wide stages show two pages. Narrow stages show one page and keep it centred.
 */
export default function PassportBook3D({ pages: source, covers, gloss, blank, tab, label }: {
  pages: ReactNode[]; covers: Covers; gloss: Gloss; blank: ReactNode; tab: Tab; label: string
}) {
  const t = useUiTranslation()
  const stage = useRef<HTMLDivElement>(null)
  const book = useRef<HTMLDivElement>(null)
  const frame = useRef(0)
  const progress = useRef(0)
  const attitude = useRef<Quaternion>(REST)
  const drag = useRef<Drag | null>(null)
  const dragged = useRef(false)
  const [size, setSize] = useState({ width: 0, spread: false })
  const [page, setPage] = useState(CLOSED)
  const [turning, setTurning] = useState<number | null>(null)

  const { width, spread } = size
  const pages = spread && source.length % 2 ? [...source.slice(0, -1), blank, source[source.length - 1]] : source
  const leaves = buildLeaves(pages, covers, blank, spread, tab)
  const total = leaves.length
  const turned = turnedLeaves(page, pages.length, spread)
  const active = turning === null ? null : leaves[turning]
  const leftLeaf = (turning ?? turned) - 1, rightLeaf = turning === null ? turned : turning + 1
  const left = leaves[leftLeaf]
  const right = leaves[rightLeaf]
  const closed = turning === null && turned === 0

  useLayoutEffect(() => {
    const node = stage.current
    if (!node) return
    const measure = () => {
      const room = node.clientWidth, wide = room >= SPREAD_MIN
      const byHeight = Math.max(240, (window.innerHeight * 0.64) / 1.42)
      const fit = Math.min(byHeight, wide ? Math.min(400, room * 0.4) : Math.min(360, room * 0.8))
      setSize({ width: Math.floor(fit / STRIPS) * STRIPS, spread: wide })
    }
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(node)
    return () => observer.disconnect()
  }, [])

  const paint = useCallback((leaf: number | null, value: number, rest: number) => {
    const node = book.current
    if (!node) return
    const rigid = leaf === 0 || leaf === total - 1
    const { spine, bend, lift } = leafPose(value, rigid ? 1 : STRIPS)
    // The book is centred while closed. The spine moves to the middle as the cover opens.
    const opened = leaf === 0 ? value : leaf === null && rest === 0 ? 0 : 1
    const ended = leaf === total - 1 ? value : 0
    const shift = spread ? (opened - 1 + ended) / 2 : ended - 0.5
    node.style.setProperty('--spine', `${spine}deg`)
    // A board turns about its lower face at the start and its upper face at the end, so it lands flat.
    node.style.setProperty('--sink', `${rigid ? 5 * (value - 1) : 0}px`)
    node.style.setProperty('--bend', `${bend}deg`)
    node.style.setProperty('--lift', String(lift))
    node.style.setProperty('--shift', String(shift))
    if (rigid) {
      const half = (-Math.PI * value) / 2
      setLight(node, [0, Math.sin(half), 0, Math.cos(half)])
    } else {
      for (let edge = 0; edge <= STRIPS; edge++) {
        const [front, back] = paperShade((edge - 0.5) * -bend - spine)
        node.style.setProperty(`--front-${edge}`, front.toFixed(3))
        node.style.setProperty(`--back-${edge}`, back.toFixed(3))
      }
    }
  }, [spread, total])

  useLayoutEffect(() => {
    paint(turning, progress.current, turned)
    if (closed && book.current) setLight(book.current, attitude.current)
  }, [paint, turning, turned, width, closed])
  useEffect(() => () => cancelAnimationFrame(frame.current), [])

  const animate = (duration: number, step: (t: number) => void, done: () => void) => {
    cancelAnimationFrame(frame.current)
    const start = performance.now()
    const tick = (now: number) => {
      const time = Math.min(1, Math.max(0, (now - start) / duration))
      step(time)
      if (time < 1) frame.current = requestAnimationFrame(tick)
      else done()
    }
    frame.current = requestAnimationFrame(tick)
  }
  const tilt = (value: Quaternion, scale = 1) => {
    const { axis, angle } = axisAngle(value)
    const node = book.current
    if (!node) return
    node.style.setProperty('--tumble', `${axis.join(',')},${angle * scale}deg`)
    const half = (angle * scale * Math.PI) / 360, share = Math.sin(half) / Math.hypot(...axis)
    setLight(node, [axis[0] * share, axis[1] * share, axis[2] * share, Math.cos(half)])
  }
  const sendHome = (from: Quaternion) => {
    attitude.current = from
    tilt(from)
    animate(900, time => tilt(from, 1 - easeInOut(time)), () => { attitude.current = REST })
  }
  const settle = (leaf: number, target: 0 | 1, ease = easeInOut) => {
    const from = progress.current
    animate(Math.max(220, TURN_MS * Math.abs(target - from)), time => {
      progress.current = from + (target - from) * ease(time)
      paint(leaf, progress.current, leaf)
    }, () => {
      setPage(pageAfter(leaf + target, pages.length, spread))
      setTurning(null)
      // The back cover is up. Turn the whole book over to its front.
      if (leaf + target === total) sendHome(FACE_DOWN)
    })
  }
  const begin = (direction: 1 | -1) => {
    const leaf = direction > 0 ? turned : turned - 1
    if (turning !== null || leaf < 0 || leaf >= total) return null
    cancelAnimationFrame(frame.current)
    attitude.current = REST
    book.current?.style.removeProperty('--tumble')
    progress.current = direction > 0 ? 0 : 1
    setTurning(leaf)
    return leaf
  }
  const turn = (direction: 1 | -1) => {
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) {
      setPage(pageAfter(Math.min(total, Math.max(0, turned + direction)), pages.length, spread))
      return
    }
    const leaf = begin(direction)
    if (leaf !== null) settle(leaf, direction > 0 ? 1 : 0)
  }
  const onPointerDown = (event: PointerEvent<HTMLDivElement>) => {
    dragged.current = false
    if (event.button !== 0 || turning !== null) return
    drag.current = { id: event.pointerId, x: event.clientX, y: event.clientY, lastX: event.clientX, lastY: event.clientY, time: event.timeStamp, speed: 0, mode: 'idle', from: 0 }
  }
  const onPointerMove = (event: PointerEvent<HTMLDivElement>) => {
    const box = event.currentTarget.getBoundingClientRect()
    book.current?.style.setProperty('--shine', `${((event.clientX - box.left) / box.width) * 100}%`)
    const state = drag.current
    if (!state || state.id !== event.pointerId) return
    const dx = event.clientX - state.x
    if (state.mode === 'idle') {
      if (Math.hypot(dx, event.clientY - state.y) < 6) return
      if (closed) {
        cancelAnimationFrame(frame.current)
        state.mode = 'tumble'
      } else {
        if (begin(dx < 0 ? 1 : -1) === null) return
        state.mode = 'turn'
        state.from = progress.current
      }
      dragged.current = true
      event.currentTarget.setPointerCapture(event.pointerId)
    }
    if (state.mode === 'tumble') {
      attitude.current = tumble(attitude.current, event.clientX - state.lastX, event.clientY - state.lastY)
      tilt(attitude.current)
    } else if (turning !== null) {
      progress.current = Math.min(1, Math.max(0, state.from - dx / (width * 1.6)))
      paint(turning, progress.current, turning)
    }
    state.speed = (event.clientX - state.lastX) / Math.max(1, event.timeStamp - state.time)
    state.time = event.timeStamp
    state.lastX = event.clientX
    state.lastY = event.clientY
  }
  const onPointerEnd = (event: PointerEvent<HTMLDivElement>) => {
    const state = drag.current
    if (!state || state.id !== event.pointerId) return
    drag.current = null
    if (state.mode === 'turn' && turning !== null) {
      const target = Math.abs(state.speed) > 0.35 ? (state.speed < 0 ? 1 : 0) : progress.current > 0.5 ? 1 : 0
      settle(turning, target, time => 1 - (1 - time) ** 3)
    } else if (state.mode === 'tumble') {
      sendHome(attitude.current)
    }
  }
  const onKeyDown = (event: KeyboardEvent) => {
    if (event.key !== 'ArrowRight' && event.key !== 'ArrowLeft') return
    event.preventDefault()
    turn(event.key === 'ArrowRight' ? 1 : -1)
  }

  const half = 'absolute inset-y-0 w-(--page-w)'
  const shade = 'pointer-events-none absolute inset-0 bg-slate-950 opacity-[calc(var(--lift)*.22)]'
  return <div ref={stage} role="group" aria-label={label} onKeyDown={onKeyDown}
    className="relative isolate w-full touch-pan-y select-none overflow-hidden rounded-ui-xl"
    onPointerDown={onPointerDown} onPointerMove={onPointerMove} onPointerUp={onPointerEnd} onPointerCancel={onPointerEnd}
    onDragStart={event => event.preventDefault()}
    onClickCapture={event => { if (dragged.current) { dragged.current = false; event.preventDefault(); event.stopPropagation() } }}>
    <PassportMat />
    {width > 0 && <div style={{ '--page-w': `${width}px` } as CSSProperties} className="relative flex justify-center py-[calc(var(--page-w)*.27)] perspective-[calc(var(--page-w)*3.8)]">
      <div ref={book} className="relative shrink-0 h-[calc(var(--page-w)*1.42)] w-[calc(var(--page-w)*2)] transform-3d [transform:translateX(calc(var(--shift)*var(--page-w)))]">
        {closed ? <ClosedBook front={covers.front} back={covers.back} tab={tab} gloss={gloss} onOpen={() => turn(1)} label={t('profile.passportOpen')} /> : <>
          {TAB_LEAF < leftLeaf && <div className={cn(half, 'right-1/2')}>{tab.back}</div>}
          {TAB_LEAF > rightLeaf && <div className={cn(half, 'left-1/2')}>{tab.front}</div>}
          {left && <div data-side="left" className={cn(half, 'right-1/2 drop-shadow-lg')}>{left.back}{active && <div className={shade} />}</div>}
          {right && <div data-side="right" className={cn(half, 'left-1/2 drop-shadow-lg')}>{right.front}{active && <div className={shade} />}</div>}
          {active && <div inert className={cn(half, 'left-1/2 transform-3d')}><Strip leaf={active} index={0} count={active.rigid ? 1 : STRIPS} gloss={gloss} /></div>}
        </>}
      </div>
    </div>}
    <PassportFoliage />
    <Button variant="ghost" size="icon" aria-label={t('profile.passportPrevious')} disabled={turned === 0} onClick={() => turn(-1)}
      className={cn("absolute left-2 z-10 size-11 rounded-full bg-slate-950/75 text-white hover:bg-slate-950 hover:text-white disabled:opacity-0", spread ? "top-1/2 -translate-y-1/2" : "bottom-3")}><ChevronLeft /></Button>
    <Button variant="ghost" size="icon" aria-label={t('profile.passportNext')} onClick={() => turn(1)}
      className={cn("absolute right-2 z-10 size-11 rounded-full bg-slate-950/75 text-white hover:bg-slate-950 hover:text-white disabled:opacity-0", spread ? "top-1/2 -translate-y-1/2" : "bottom-3")}><ChevronRight /></Button>
    <p aria-live="polite" className="sr-only">{closed || page >= pages.length ? '' : t('profile.passportPage', { page: String(page + 1), total: String(pages.length) })}</p>
  </div>
}
