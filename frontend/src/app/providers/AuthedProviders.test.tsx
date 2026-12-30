// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import type { EntityStore } from '../../shared/api/entityStore'
import { useEntityStore } from '../../shared/context/EntityStoreContext'
import AuthedProviders from './AuthedProviders'

vi.mock('../hooks/useApiRequest', () => ({ useApiRequest: () => ({}) }))

it('gives each signed-in tree its own entity store and drops it on unmount', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const seen: (EntityStore | null)[] = []
  function Probe() {
    seen.push(useEntityStore())
    return null
  }
  const mount = async () => {
    const root = createRoot(document.createElement('div'))
    await act(async () => root.render(
      <AuthedProviders session={{} as never} sessionRef={{ current: null }} sessionClient={{} as never} responseCache={{ current: null } as never}>
        <Probe />
      </AuthedProviders>,
    ))
    return { root, store: seen[seen.length - 1] }
  }

  const first = await mount()
  expect(first.store).not.toBeNull()
  expect(first.store?.isClosed).toBe(false)
  await act(async () => first.root.unmount())
  expect(first.store?.isClosed).toBe(true)

  const second = await mount()
  expect(second.store).not.toBe(first.store)
  expect(second.store?.isClosed).toBe(false)
  await act(async () => second.root.unmount())
  vi.unstubAllGlobals()
})
