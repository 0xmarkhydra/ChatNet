// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { useCollectionPreviews, type Choice } from './useCollectionChoices'
import type { TravelReference } from '../api/travelResources'

it('resolves collection-only posts with the authorized post endpoint and keeps inaccessible posts as references', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const request = vi.fn(async (path: string) => path.includes('/42?')
    ? Response.json({ id: 42, content: 'Nha Trang trip', attachments: [{ kind: 'image', url: '/beach.jpg' }] })
    : new Response(null, { status: 403 }))
  const refs: TravelReference[] = [{ placeId: null, postId: 42 }, { placeId: null, postId: 43 }]
  function Probe({ enabled }: { enabled: boolean }) {
    const previews = useCollectionPreviews(request, refs, new Map<string, Choice>(), enabled)
    return <output>{JSON.stringify([...previews.values()])}</output>
  }
  try {
    await act(async () => root.render(<Probe enabled />))
    expect(request.mock.calls.map(([path]) => path)).toEqual(['/api/posts/42?comments=none', '/api/posts/43?comments=none'])
    expect(host.textContent).toContain('Nha Trang trip')
    expect(host.textContent).toContain('/beach.jpg')
    expect(host.textContent).not.toContain('post:43')
    await act(async () => root.render(<Probe enabled={false} />))
    expect(host.textContent).toBe('[]')
  } finally { await act(async () => root.unmount()); host.remove(); vi.unstubAllGlobals() }
})
