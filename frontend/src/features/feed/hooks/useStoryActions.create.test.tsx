// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import { useStoryActions, type UseStoryActionsDeps } from './useStoryActions'
import type { StoryDraft } from '../types'

beforeEach(() => { vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true) })
afterEach(() => { vi.unstubAllGlobals(); vi.unstubAllEnvs() })

const api = vi.hoisted(() => ({
  request: vi.fn(), save: vi.fn(), mark: vi.fn(), remove: vi.fn(), notice: vi.fn(),
}))
vi.mock('../../../shared/context/SessionContext', () => ({
  useSession: () => ({ session: { sessionId: 's', user: { id: 2 } }, sessionRef: { current: { sessionId: 's' } } }),
}))
vi.mock('../../../shared/context/ApiContext', () => ({ useApi: () => ({ apiFetch: api.request }) }))
vi.mock('../../../shared/context/NoticeContext', () => ({ useNotice: () => ({ setNotice: api.notice }) }))
vi.mock('../lib/storyDraftStorage', () => ({ saveStoryDraft: api.save, markStorySubmitted: api.mark, deleteStoryDraft: api.remove }))

it.each([[201, null], [400, null], [503, null], [503, 201], [503, 400]] as const)('retains the editable snapshot until a confirmed create (%i, replay %s)', async (status, replayStatus) => {
  vi.clearAllMocks()
  vi.stubEnv('VITE_FEED_CREATE_IDEMPOTENCY', status === 503 ? '1' : '0')
  vi.stubEnv('VITE_FEED_CREATE_REPLAY', replayStatus === null ? '0' : '1')
  const input = { text: 'Story', background: 'berry' as const }
  const draft: StoryDraft = { kind: 'text', input }
  const saved = { ...draft, storageKey: '2:revision' }
  api.save.mockResolvedValue(saved)
  let respond!: (value: Response) => void
  api.request.mockImplementation(() => new Promise<Response>(resolve => { respond = resolve }))
  const deps: UseStoryActionsDeps = {
    name: 'user', mediaUploading: null, mediaUploadProgress: null, storyBusy: false,
    refreshStories: vi.fn(), setActiveStoryId: vi.fn(), setChatOnline: vi.fn(), setStories: vi.fn(),
    setStoryBusy: vi.fn(), setStoryDraft: vi.fn(), retryQueuedChatMessages: vi.fn(),
    updateChatOutbox: vi.fn(), uploadMediaFiles: vi.fn(),
  }
  let actions!: ReturnType<typeof useStoryActions>
  function Probe() { actions = useStoryActions(deps); return null }
  const root = createRoot(document.createElement('div'))
  try {
    await act(async () => root.render(<Probe />))
    await act(async () => { await actions.createStory(input, draft) })
    expect(api.save).toHaveBeenCalledWith('2', draft)
    expect(api.mark).toHaveBeenCalledWith(saved, true)
    expect(actions.pendingStoryView).toEqual({ status: 'posting', percent: null, kind: 'Chữ' })
    expect(api.remove).not.toHaveBeenCalled()
    await act(async () => respond(Response.json(status === 201 ? { id: 12, ...input } : { error: 'Rejected' }, { status })))
    if (replayStatus !== null) {
      expect(api.request).toHaveBeenCalledTimes(2)
      expect(api.remove).not.toHaveBeenCalled()
      await act(async () => respond(Response.json(replayStatus === 201 ? { id: 12, ...input } : { error: 'Rejected' }, { status: replayStatus })))
    }
    if (status === 201 || replayStatus === 201) expect(api.remove).toHaveBeenCalledWith(saved.storageKey)
    else {
      expect(api.remove).not.toHaveBeenCalled()
      expect(actions.pendingStory?.status).toBe(status === 400 ? 'failed' : 'unconfirmed')
      expect(actions.pendingStoryView?.status).toBe(status === 400 ? 'failed' : 'unconfirmed')
      if (status === 400) {
        await act(async () => actions.retryStory())
        expect(deps.setStoryDraft).toHaveBeenLastCalledWith(saved)
      } else expect(deps.refreshStories).toHaveBeenCalledOnce()
    }
    expect(api.request).toHaveBeenCalledTimes(replayStatus === null ? 1 : 2)
    if (replayStatus !== null) {
      expect(api.request.mock.calls[0][1].body).toBe(api.request.mock.calls[1][1].body)
      expect(new Headers(api.request.mock.calls[0][1].headers).get('Idempotency-Key')).toBe(new Headers(api.request.mock.calls[1][1].headers).get('Idempotency-Key'))
    }
    const key = new Headers(api.request.mock.calls[0][1].headers).get('Idempotency-Key')
    if (status === 503) expect(key).toMatch(/^[A-Za-z0-9_-]{22,100}$/)
    else expect(key).toBeNull()
  } finally { await act(async () => root.unmount()) }
})