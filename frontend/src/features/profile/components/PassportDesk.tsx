import { useEffect, useId, useRef } from 'react'

const LEAVES = [
  [40, 60, 20], [120, 20, -35], [95, 130, 60], [30, 210, -20], [110, 270, 35], [40, 350, 10], [170, 90, 80],
  [560, 40, 25], [640, 90, -30], [600, 170, 70], [700, 200, 15], [540, 250, -50], [650, 300, 40], [720, 60, 60],
  [760, 340, -15], [470, 330, 30], [430, 120, -65], [500, 400, 80], [830, 150, 20], [860, 280, -40],
] as const

/** The cutting mat under the book. */
export function PassportMat() {
  return <div aria-hidden="true" className="pointer-events-none absolute inset-0 bg-emerald-700 bg-[radial-gradient(ellipse_at_45%_35%,var(--color-emerald-400),transparent_65%)]">
    <div className="absolute inset-4 border border-dashed border-white/60 bg-[linear-gradient(to_right,rgb(255_255_255/.22)_1px,transparent_1px),linear-gradient(to_bottom,rgb(255_255_255/.22)_1px,transparent_1px)] bg-size-[28px_28px] sm:inset-7" />
  </div>
}

/** Soft leaf shadows that fall on the mat and on the book, and sway slowly. */
export function PassportFoliage() {
  const id = useId()
  const ref = useRef<SVGSVGElement>(null)
  useEffect(() => {
    const node = ref.current
    if (!node?.animate || matchMedia('(prefers-reduced-motion: reduce)').matches) return
    const sway = node.animate(
      [{ transform: 'translate(-1.5%,-1%) rotate(-1.2deg)' }, { transform: 'translate(1.5%,1.5%) rotate(1.6deg)' }],
      { duration: 7000, direction: 'alternate', iterations: Infinity, easing: 'ease-in-out' },
    )
    return () => sway.cancel()
  }, [])
  return <div aria-hidden="true" className="pointer-events-none absolute inset-0 overflow-hidden mix-blend-multiply">
    <svg ref={ref} viewBox="0 0 900 440" preserveAspectRatio="xMidYMid slice" className="absolute -inset-[6%] size-[112%] text-emerald-950 opacity-30 will-change-transform">
      <defs><filter id={id} x="-10%" y="-10%" width="120%" height="120%"><feGaussianBlur stdDeviation="9" /></filter></defs>
      <g filter={`url(#${id})`} fill="currentColor">
        {LEAVES.map(([x, y, angle]) => <g key={`${x}-${y}`} transform={`translate(${x} ${y}) rotate(${angle})`}>
          <ellipse rx="42" ry="25" /><ellipse cx="38" cy="30" rx="32" ry="20" transform="rotate(50 38 30)" /><ellipse cx="-30" cy="28" rx="30" ry="18" transform="rotate(-40 -30 28)" />
        </g>)}
      </g>
    </svg>
  </div>
}
