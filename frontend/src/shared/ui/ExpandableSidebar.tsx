import { useLayoutEffect, useRef, type ReactNode } from 'react'
import type { LucideIcon } from 'lucide-react'
import { cn } from '../lib/utils'
import { Button } from './button'

export type SidebarItem = {
  key: string
  label: string
  Icon: LucideIcon
  active: boolean
  action: () => void
  count?: number
  keyShortcuts?: string
  describedBy?: string
  badge?: string
  disabled?: boolean
}

// The label's layout is identical in both rail modes; only the collapsed
// mode hides/translates it. Keep all state variants on the same named group.
export const sidebarCopyClass = 'pointer-events-none invisible -translate-x-4 opacity-0 motion-safe:transition-[opacity,translate,visibility] motion-safe:duration-200 group-hover/sidebar:visible group-hover/sidebar:translate-x-0 group-hover/sidebar:opacity-100 group-has-[:focus-visible]/sidebar:visible group-has-[:focus-visible]/sidebar:translate-x-0 group-has-[:focus-visible]/sidebar:opacity-100 group-data-[collapsible=false]/sidebar:visible group-data-[collapsible=false]/sidebar:translate-x-0 group-data-[collapsible=false]/sidebar:opacity-100 group-data-[collapsible=false]/sidebar:transition-none'
export const sidebarWidthClass = 'w-sidebar-item group-hover/sidebar:w-full group-has-[:focus-visible]/sidebar:w-full group-data-[collapsible=false]/sidebar:w-full'
export const sidebarLabelClass = cn('absolute inset-y-0 left-sidebar-item flex items-center whitespace-nowrap text-ui-body font-medium group-aria-[current=page]/sidebar-item:font-semibold', sidebarCopyClass)
export const sidebarLinkClass = cn('app-sidebar-link group/sidebar-item relative box-border h-sidebar-row min-h-sidebar-row shrink-0 justify-start gap-4 rounded-ui-md px-4.5 text-start text-ui-body font-semibold text-muted-foreground pointer-events-auto cursor-pointer hover:bg-accent/50 hover:text-primary focus-visible:ring-0 focus-visible:ring-offset-0 focus-visible:outline-2 focus-visible:outline-solid focus-visible:outline-primary focus-visible:outline-offset-[-3px] motion-reduce:transition-none motion-safe:hover:[&>svg]:animate-[soco-nav-icon-pop_var(--soco-motion-standard)_var(--soco-motion-ease)] motion-safe:focus-visible:[&>svg]:animate-[soco-nav-icon-pop_var(--soco-motion-standard)_var(--soco-motion-ease)]', sidebarWidthClass)
export const sidebarCountClass = 'app-sidebar-count absolute left-8 top-0.75 grid h-4.75 min-w-4.75 place-items-center rounded-full bg-primary px-1.25 text-ui-micro font-bold leading-none text-primary-foreground'
export const sidebarActiveClass = 'is-active bg-accent text-primary font-bold'

type Props = {
  label: string
  navLabel: string
  items: readonly SidebarItem[]
  className?: string
  /** Keep the rail expanded when false. */
  collapsible?: boolean
  header?: ReactNode
  footer?: ReactNode
  countClassName?: string
  navDescription?: ReactNode
}

/** Shared desktop rail: existing shell geometry, hover/focus expansion and active pill. */
export default function ExpandableSidebar({ label, navLabel, items, className, header, footer, navDescription, countClassName, collapsible = true }: Props) {
  const activeKey = [...items].reverse().find(item => item.active)?.key ?? ''
  const navRef = useRef<HTMLElement>(null)
  const activeButtonRef = useRef<HTMLButtonElement>(null)
  const pillRef = useRef<HTMLSpanElement>(null)
  const previousActiveKey = useRef<string | null>(null)
  const slideTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null)

  useLayoutEffect(() => {
    const nav = navRef.current
    const activeButton = activeButtonRef.current
    const pill = pillRef.current
    if (!nav || !pill) return
    if (!activeButton) {
      pill.style.opacity = '0'
      pill.classList.remove('is-ready', 'is-sliding')
      if (slideTimerRef.current) clearTimeout(slideTimerRef.current)
      previousActiveKey.current = activeKey
      return
    }

    const measure = (animate = false) => {
      const navRect = nav.getBoundingClientRect()
      const buttonRect = activeButton.getBoundingClientRect()
      if (!buttonRect.width || !buttonRect.height) return
      const left = buttonRect.left - navRect.left - nav.clientLeft + nav.scrollLeft
      const top = buttonRect.top - navRect.top - nav.clientTop + nav.scrollTop
      const previousTop = Number.parseFloat(pill.style.getPropertyValue('--sidebar-pill-y'))
      pill.style.setProperty('--sidebar-pill-x', `${left}px`)
      pill.style.setProperty('--sidebar-pill-y', `${top}px`)
      pill.style.setProperty('--sidebar-pill-w', `${buttonRect.width}px`)
      pill.style.setProperty('--sidebar-pill-h', `${buttonRect.height}px`)

      if (!pill.classList.contains('is-ready')) {
        void pill.offsetWidth
        pill.classList.add('is-ready')
      }
      pill.style.opacity = '1'
      if (animate) {
        pill.dataset.direction = top >= (Number.isNaN(previousTop) ? top : previousTop) ? 'down' : 'up'
        pill.classList.remove('is-sliding')
        void pill.offsetWidth
        pill.classList.add('is-sliding')
        if (slideTimerRef.current) clearTimeout(slideTimerRef.current)
        slideTimerRef.current = setTimeout(() => pill.classList.remove('is-sliding'), 420)
      }
    }

    const animate = previousActiveKey.current !== null && previousActiveKey.current !== activeKey
    previousActiveKey.current = activeKey
    measure(animate)
    const update = () => measure()
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(update)
    observer?.observe(nav)
    observer?.observe(activeButton)
    nav.addEventListener('scroll', update)
    window.addEventListener('resize', update)

    return () => {
      observer?.disconnect()
      nav.removeEventListener('scroll', update)
      window.removeEventListener('resize', update)
      if (slideTimerRef.current) clearTimeout(slideTimerRef.current)
      pill.classList.remove('is-sliding')
    }
  }, [activeKey, collapsible])


  return (
    <aside className={cn(
      'app-sidebar group/sidebar fixed inset-y-0 left-0 z-30 box-border hidden flex-col overflow-visible bg-transparent px-2.25 pt-5 pb-3.75 text-foreground app-desktop:flex before:pointer-events-none before:absolute before:inset-y-0 before:left-0 before:z-0 before:box-border before:border-r before:border-solid before:border-border-subtle before:bg-card before:content-[\'\'] motion-safe:before:transition-[width,box-shadow] motion-safe:before:duration-[240ms] motion-safe:before:ease-[cubic-bezier(.2,.8,.2,1)] [&>*]:relative [&>*]:z-10',
      collapsible
        ? 'w-sidebar-rail before:w-sidebar-rail hover:w-sidebar-expanded has-[:focus-visible]:w-sidebar-expanded hover:before:w-sidebar-expanded has-[:focus-visible]:before:w-sidebar-expanded hover:before:shadow-ui-overlay has-[:focus-visible]:before:shadow-ui-overlay'
        : 'w-sidebar-expanded before:w-sidebar-expanded',
      className,
    )} data-collapsible={collapsible} aria-label={label}>
      {header}
      <nav className={'app-sidebar-nav relative flex min-h-0 w-sidebar-content flex-1 flex-col gap-1.75 overflow-x-hidden overflow-y-auto [scrollbar-width:none] [&::-webkit-scrollbar]:hidden pointer-events-none group-hover/sidebar:pointer-events-auto group-has-[:focus-visible]/sidebar:pointer-events-auto group-data-[collapsible=false]/sidebar:pointer-events-auto'} aria-label={navLabel} ref={navRef}>
        <span ref={pillRef} aria-hidden="true" className="sidebar-liquid-pill pointer-events-none absolute z-0 box-border left-[var(--sidebar-pill-x,0px)] top-[var(--sidebar-pill-y,0px)] w-[var(--sidebar-pill-w,58px)] h-[var(--sidebar-pill-h,51px)] rounded-ui-md border border-solid border-primary/20 bg-primary/15 shadow-ui-sm opacity-0 [&.is-ready]:opacity-100 motion-safe:transition-[left,top,width,height,opacity] motion-safe:duration-[420ms] motion-safe:ease-[cubic-bezier(.34,1.4,.5,1)] motion-safe:[&.is-sliding[data-direction=down]]:origin-top motion-safe:[&.is-sliding[data-direction=down]]:animate-[app-sidebar-liquid-down_420ms_cubic-bezier(.34,1.4,.5,1)_both] motion-safe:[&.is-sliding[data-direction=up]]:origin-bottom motion-safe:[&.is-sliding[data-direction=up]]:animate-[app-sidebar-liquid-up_420ms_cubic-bezier(.34,1.4,.5,1)_both]"/>
        {items.map(({ key, label: itemLabel, Icon, active, action, count, keyShortcuts, describedBy, badge, disabled }) => (
          <Button variant="ghost" key={key} disabled={disabled} aria-label={badge ? `${itemLabel} (${badge})` : itemLabel} aria-keyshortcuts={keyShortcuts}
            aria-describedby={count ? describedBy : undefined}
            className={cn(sidebarLinkClass, active && 'is-active bg-transparent text-primary font-bold hover:bg-transparent')}
            aria-current={active ? 'page' : undefined} ref={active ? activeButtonRef : undefined} onClick={action}>
            <Icon size={22} strokeWidth={1.8} aria-hidden="true"/>
            <span className={sidebarLabelClass}>{itemLabel}</span>
            {badge && <span className={cn('absolute end-3 rounded-full bg-muted px-2 text-ui-caption text-muted-foreground', sidebarCopyClass)} aria-hidden="true">{badge}</span>}
            {count ? <b className={cn(sidebarCountClass, countClassName)} aria-hidden="true">{count > 99 ? '99+' : count}</b> : null}
          </Button>
        ))}
        {navDescription}
      </nav>
      {footer}
    </aside>
  )
}