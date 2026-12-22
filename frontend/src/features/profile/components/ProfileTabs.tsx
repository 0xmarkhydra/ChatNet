import { useUiTranslation } from '@/shared/i18n/locale'
import { useLayoutEffect, useRef, type ReactNode } from 'react'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'

type Props<T extends string> = {
  idPrefix?: string
  tabs: { id: T; label: string }[]
  active: T
  onChange: (tab: T) => void
  action?: ReactNode
  className?: string
}

export default function ProfileTabs<T extends string>({ idPrefix = 'profile-page', tabs, active, onChange, action, className }: Props<T>) {
  const trUi = useUiTranslation()
  const tabbarRef = useRef<HTMLDivElement>(null)
  const activeTabRef = useRef<HTMLButtonElement>(null)

  useLayoutEffect(() => {
    const tabbar = tabbarRef.current
    const tab = activeTabRef.current
    if (!tabbar || !tab) return
    const placeIndicator = () => {
      const bar = tabbar.getBoundingClientRect()
      const current = tab.getBoundingClientRect()
      tabbar.style.setProperty('--profile-tab-x', `${current.left - bar.left + tabbar.scrollLeft}px`)
      tabbar.style.setProperty('--profile-tab-width', `${current.width}px`)
      tabbar.classList.add('is-measured')
    }
    revealTab(tabbar, tab)
    placeIndicator()
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(placeIndicator)
    observer?.observe(tabbar)
    tabbar.querySelectorAll('[role="tab"]').forEach(element => observer?.observe(element))
    tabbar.addEventListener('scroll', placeIndicator, { passive: true })
    window.addEventListener('resize', placeIndicator)
    return () => {
      observer?.disconnect()
      tabbar.removeEventListener('scroll', placeIndicator)
      window.removeEventListener('resize', placeIndicator)
    }
  }, [active, trUi])

  return (
    <div className={cn("profile-page-tabbar sticky top-0 z-12 mx-auto box-border flex min-h-[61px] w-full max-w-[1060px] items-center gap-1 overflow-x-auto font-semibold border-0 border-t border-solid border-border-subtle bg-card px-6 shadow-[0_2px_10px_rgba(30,51,96,.06)] app-mobile:min-h-[52px] app-mobile:px-2.5", className)} ref={tabbarRef} role="tablist" aria-label={trUi("common.ui.chooseProfileContent")}>
      <span className="profile-page-tab-indicator pointer-events-none absolute bottom-0 left-0 h-0.75 w-[var(--profile-tab-width,0px)] rounded-t-[--spacing(0.75)] bg-primary opacity-0 [transform:translateX(var(--profile-tab-x,0px))] [transition:transform_360ms_cubic-bezier(.22,1,.36,1),width_360ms_cubic-bezier(.22,1,.36,1)] motion-reduce:[transition:none] [.is-measured>&]:opacity-100" aria-hidden="true" />
      {tabs.map((tab, index) => (
        <button key={tab.id} type="button" role="tab" id={`${idPrefix}-tab-${tab.id}`}
          aria-selected={active === tab.id} aria-controls={`${idPrefix}-tab-content`}
          tabIndex={active === tab.id ? 0 : -1}
          ref={active === tab.id ? activeTabRef : undefined}
          className={`relative z-[1] my-1.5 min-h-12 shrink-0 whitespace-nowrap cursor-pointer rounded-[10px] border-0 bg-transparent px-[18px] text-[15px] font-semibold text-muted-foreground transition-colors duration-200 hover:bg-accent app-mobile:min-h-11 app-mobile:px-3 ${active === tab.id ? 'is-active text-primary' : ''}`} onClick={() => onChange(tab.id)}
          onKeyDown={event => {
            const target = event.key === 'ArrowRight' ? (index + 1) % tabs.length
              : event.key === 'ArrowLeft' ? (index + tabs.length - 1) % tabs.length
              : event.key === 'Home' ? 0 : event.key === 'End' ? tabs.length - 1 : -1
            if (target < 0) return
            event.preventDefault()
            onChange(tabs[target].id)
            tabbarRef.current?.querySelectorAll<HTMLButtonElement>('[role="tab"]')[target]?.focus()
          }}>{tab.label}</button>
      ))}
      {action}
    </div>
  )
}

// Scroll the tab strip without moving any vertical scroll ancestor.
function revealTab(strip: HTMLElement, tab: HTMLElement) {
  const frame = strip.getBoundingClientRect()
  const item = tab.getBoundingClientRect()
  if (item.left < frame.left) strip.scrollLeft -= frame.left - item.left
  else if (item.right > frame.right) strip.scrollLeft += item.right - frame.right
}

export function ProfileMobileTabs<T extends string>({ tabs, active, onChange, action, className }: Props<T>) {
  const t = useUiTranslation()
  const stripRef = useRef<HTMLDivElement>(null)
  const activeRef = useRef<HTMLButtonElement>(null)
  useLayoutEffect(() => {
    const strip = stripRef.current
    const tab = activeRef.current
    if (!strip || !tab) return
    const reveal = () => revealTab(strip, tab)
    reveal()
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(reveal)
    observer?.observe(strip)
    strip.querySelectorAll('button').forEach(element => observer?.observe(element))
    return () => observer?.disconnect()
  }, [active, t])
  return (
    <div className={cn('sticky top-0 z-12 flex w-full min-w-0 shrink-0 items-center gap-ui-1 border-b border-border-subtle bg-card px-ui-4 py-ui-2 box-border', className)}>
      <div ref={stripRef} role="group" aria-label={t('profile.profileContent')} className="flex min-w-0 flex-1 gap-ui-2 overflow-x-auto text-ui-body font-semibold">
        {tabs.map(tab => <Button key={tab.id} ref={active === tab.id ? activeRef : undefined} size="lg" variant={active === tab.id ? 'secondary' : 'ghost'} className={cn('profile-mobile-tab min-h-control-touch shrink-0 whitespace-nowrap text-foreground [&.profile-mobile-tab]:rounded-full', active === tab.id && 'bg-profile-tab-selected text-primary hover:bg-profile-tab-selected')} aria-pressed={active === tab.id} onClick={() => onChange(tab.id)}><span className={cn('contents', active === tab.id && 'font-bold')}>{tab.label}</span></Button>)}
      </div>
      {action}
    </div>
  )
}
