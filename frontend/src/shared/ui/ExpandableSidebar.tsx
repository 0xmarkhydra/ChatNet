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
}

type Props = {
  label: string
  navLabel: string
  items: readonly SidebarItem[]
  className?: string
  /** Keep the rail expanded when false. */
  collapsible?: boolean
  header?: ReactNode
  footer?: ReactNode
  navDescription?: ReactNode
}

/** Shared desktop rail: existing shell geometry, hover/focus expansion and active pill. */
export default function ExpandableSidebar({ label, navLabel, items, className, header, footer, navDescription, collapsible = true }: Props) {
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
      'app-sidebar',
      !collapsible && 'w-[250px]! before:w-[250px]! before:shadow-none! [&_.app-sidebar-link]:w-full! [&_.app-sidebar-secondary]:w-[232px]! [&_.app-sidebar-account]:w-[232px]! [&_.app-sidebar-brand-copy]:visible! [&_.app-sidebar-account-copy]:visible! [&_.app-sidebar-link>span]:visible! [&_.app-sidebar-brand-copy]:opacity-100! [&_.app-sidebar-account-copy]:opacity-100! [&_.app-sidebar-link>span]:opacity-100! [&_.app-sidebar-brand-copy]:translate-x-0! [&_.app-sidebar-account-copy]:translate-x-0! [&_.app-sidebar-link>span]:translate-x-0! [&_.app-sidebar-brand-copy]:transition-none! [&_.app-sidebar-account-copy]:transition-none! [&_.app-sidebar-link>span]:transition-none!',
      className,
    )} data-collapsible={collapsible} aria-label={label}>
      {header}
      <nav className={cn('app-sidebar-nav relative', !collapsible && 'pointer-events-auto!')} aria-label={navLabel} ref={navRef}>
        <span ref={pillRef} aria-hidden="true" className="sidebar-liquid-pill pointer-events-none absolute z-0 box-border left-[var(--sidebar-pill-x,0px)] top-[var(--sidebar-pill-y,0px)] w-[var(--sidebar-pill-w,58px)] h-[var(--sidebar-pill-h,51px)] rounded-[12px] border border-primary/20 bg-primary/15 opacity-0 [&.is-ready]:opacity-100 motion-safe:transition-[left,top,width,height,opacity] motion-safe:duration-[420ms] motion-safe:ease-[cubic-bezier(.34,1.4,.5,1)] motion-safe:[&.is-sliding[data-direction=down]]:origin-top motion-safe:[&.is-sliding[data-direction=down]]:animate-[app-sidebar-liquid-down_420ms_cubic-bezier(.34,1.4,.5,1)_both] motion-safe:[&.is-sliding[data-direction=up]]:origin-bottom motion-safe:[&.is-sliding[data-direction=up]]:animate-[app-sidebar-liquid-up_420ms_cubic-bezier(.34,1.4,.5,1)_both]"/>
        {items.map(({ key, label: itemLabel, Icon, active, action, count, keyShortcuts, describedBy }) => (
          <Button variant="ghost" key={key} aria-label={itemLabel} aria-keyshortcuts={keyShortcuts}
            aria-describedby={count ? describedBy : undefined}
            className={cn('app-sidebar-link justify-start', active && 'is-active bg-transparent!')}
            aria-current={active ? 'page' : undefined} ref={active ? activeButtonRef : undefined} onClick={action}>
            <Icon size={22} strokeWidth={1.8} aria-hidden="true"/>
            <span>{itemLabel}</span>
            {count ? <b className="app-sidebar-count" aria-hidden="true">{count > 99 ? '99+' : count}</b> : null}
          </Button>
        ))}
        {navDescription}
      </nav>
      {footer}
    </aside>
  )
}