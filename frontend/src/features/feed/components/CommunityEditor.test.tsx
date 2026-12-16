// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { ApiContext } from '@/shared/context/ApiContext'
import { UiLocaleContext } from '@/shared/i18n/locale'
import CommunityEditor from './CommunityEditor'

it('retains a private draft across locale changes and sends only one create', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const onSave = vi.fn()
  const apiFetch = vi.fn(async () => Response.json({ id: 21 }))
  const api = { apiFetch, pendingRequests: { current: new Set<symbol>() }, mutationRequests: { current: new Map() } }
  try {
    const labels = new Set()
    for (const locale of ['vi', 'en', 'zh', 'ja', 'ko']) {
      act(() => root.render(<ApiContext.Provider value={api}>
        <UiLocaleContext.Provider value={{ locale }}>
          <CommunityEditor onClose={vi.fn()} onSave={onSave} />
        </UiLocaleContext.Provider>
      </ApiContext.Provider>))
      const name = host.querySelector<HTMLInputElement>('input[name=name]')!
      if (locale === 'vi') name.value = 'Vòng quanh Tây Bắc'
      expect(name.value).toBe('Vòng quanh Tây Bắc')
      labels.add(host.querySelector('legend')?.textContent)
    }
    expect(labels.size).toBe(5)
    const form = host.querySelector('form')!
    await act(async () => {
      form.requestSubmit()
      form.requestSubmit()
    })
    expect(apiFetch).toHaveBeenCalledOnce()
    expect(apiFetch).toHaveBeenCalledWith('/api/conversations/groups', expect.objectContaining({
      method: 'POST', body: JSON.stringify({ name: 'Vòng quanh Tây Bắc', usernames: [], description: '', rules: '', topic: '', visibility: 'private' }),
    }))
    expect(onSave).toHaveBeenCalledWith(21)
  } finally {
    act(() => root.unmount())
    host.remove()
    vi.unstubAllGlobals()
  }
})
