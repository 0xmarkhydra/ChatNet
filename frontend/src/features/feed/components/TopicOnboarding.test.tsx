// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import type { ApiRequest } from '@/shared/types/api'
import TopicOnboarding from './TopicOnboarding'

const choices = Array.from({ length: 12 }, (_, i) => ({ key: `k${i}`, name: `Topic ${i}`, category: '', preference: '' }))
const request: ApiRequest = async () => Response.json({ completed: false, choices })

it('collapses long topic lists and keeps a selected topic visible', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const chip = (name: string) => Array.from(host.querySelectorAll('button')).find(button => button.textContent === name)
  const toggle = () => host.querySelector<HTMLButtonElement>('button[aria-expanded]')!
  try {
    await act(async () => root.render(<TopicOnboarding request={request} />))
    expect(chip('Topic 0')).toBeDefined()
    expect(chip('Topic 11')).toBeUndefined()
    act(() => toggle().click())
    act(() => chip('Topic 11')!.click())
    act(() => toggle().click())
    expect(chip('Topic 11')?.getAttribute('aria-pressed')).toBe('true')
    expect(chip('Topic 10')).toBeUndefined()
  } finally {
    act(() => root.unmount())
    host.remove()
    vi.unstubAllGlobals()
  }
})
