// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { Compass, Map } from 'lucide-react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import ExpandableSidebar from './ExpandableSidebar'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

describe('ExpandableSidebar', () => {
  afterEach(() => {
    vi.restoreAllMocks()
    vi.useRealTimers()
  })

  it('keeps the expanded mode independent of active-item movement', () => {
    vi.useFakeTimers()
    vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (this: HTMLElement) {
      return new DOMRect(0, this.getAttribute('aria-label') === 'Places' ? 58 : 0, 232, 51)
    })
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const navigate = vi.fn()
    const render = (active: string, collapsible?: boolean) => act(() => root.render(
      <ExpandableSidebar label="Travel" navLabel="Travel pages" collapsible={collapsible} items={[
        { key: 'overview', label: 'Overview', Icon: Compass, active: active === 'overview', action: () => navigate('overview') },
        { key: 'places', label: 'Places', Icon: Map, active: active === 'places', action: () => navigate('places') },
      ]}/>
    ))
    try {
      render('overview', false)
      const aside = host.querySelector('aside')!
      const pill = host.querySelector<HTMLElement>('.sidebar-liquid-pill')!
      expect(aside.dataset.collapsible).toBe('false')
      expect(aside.classList.contains('w-sidebar-expanded')).toBe(true)
      const label = host.querySelector('[aria-label="Overview"] > span')!
      expect(label.classList.contains('group-data-[collapsible=false]/sidebar:translate-x-0')).toBe(true)
      expect(label.classList.contains('group-data-[collapsible=false]/sidebar:visible')).toBe(true)
      expect(pill.style.getPropertyValue('--sidebar-pill-w')).toBe('232px')
      const overview = host.querySelector<HTMLButtonElement>('[aria-label="Overview"]')!
      expect(overview.classList.contains('focus-visible:outline-offset-[-3px]')).toBe(true)
      expect(overview.classList.contains('focus-visible:ring-0')).toBe(true)
      expect(overview.classList.contains('focus-visible:ring-offset-0')).toBe(true)
      expect(overview.classList.contains('focus-visible:ring-offset-2')).toBe(false)
      act(() => overview.focus())
      expect(document.activeElement).toBe(overview)
      act(() => host.querySelector<HTMLButtonElement>('[aria-label="Places"]')!.click())
      expect(navigate).toHaveBeenCalledWith('places')
      render('places', false)
      expect(host.querySelector('[aria-current="page"]')?.getAttribute('aria-label')).toBe('Places')
      expect(pill.style.getPropertyValue('--sidebar-pill-y')).toBe('58px')
      expect(pill.dataset.direction).toBe('down')
      expect(pill.classList.contains('is-sliding')).toBe(true)
      act(() => vi.advanceTimersByTime(420))
      expect(pill.classList.contains('is-sliding')).toBe(false)
      render('overview')
      expect(aside.dataset.collapsible).toBe('true')
      expect(aside.classList.contains('w-sidebar-expanded')).toBe(false)
      expect(aside.classList.contains('w-sidebar-rail')).toBe(true)
    } finally {
      act(() => root.unmount())
      host.remove()
    }
  })
})