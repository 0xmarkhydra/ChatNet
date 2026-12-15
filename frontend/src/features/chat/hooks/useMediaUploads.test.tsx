// @vitest-environment jsdom
import { act, useEffect } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { useMediaUploads, useMediaUploadController, type UseMediaUploadsDeps } from './useMediaUploads'
import { uploadPresignedFile } from '../lib/mediaUpload'
import type { MediaAttachment } from '../../../shared/utils/media'

vi.mock('../lib/mediaUpload', () => ({ uploadPresignedFile: vi.fn() }))

it('selects valid files before the feed limit and suppresses a concurrent upload before React commits', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const session = { token: 'test-token', sessionId: 'test-session', user: { id: 1, username: 'tester', email: 'test@example.test', displayName: 'Tester' } }
  const previous: MediaAttachment[] = Array.from({ length: 11 }, (_, i) => ({
    storageRef: 'old-' + i, name: 'old.jpg', sizeBytes: 1, contentType: 'image/jpeg', kind: 'image',
  }))
  const apiFetch = vi.fn(async (_path: string, init?: RequestInit) => {
    const body = JSON.parse(String(init?.body))
    return new Response(JSON.stringify({
      storageRef: 'new-file', kind: 'image', uploadUrl: 'https://example.test/put',
      downloadUrl: 'https://example.test/get', name: body.name,
    }), { status: 200 })
  })
  let updated = previous
  const sessionRef = { current: session }
  const deps: Omit<UseMediaUploadsDeps, 'mediaUploading' | 'mediaUploadAbort' | 'uploadMediaFiles'> = {
    activeConversationId: null, channelDraftKey: '', messageAttachments: [], messageSending: false, pendingPost: null,
    postAttachments: previous, selectedChannelId: 0, session, sessionRef,
    setChannelDrafts: vi.fn(),
    setMessageDrafts: vi.fn(), setNotice: vi.fn(),
    setPostAttachments: update => { updated = typeof update === 'function' ? update(updated) : update },
  }
  let completeUpload: (() => void) | undefined
  vi.mocked(uploadPresignedFile).mockImplementation(() => new Promise<void>(resolve => { completeUpload = resolve }))
  let result: ReturnType<typeof useMediaUploads> | undefined
  let controller: ReturnType<typeof useMediaUploadController> | undefined
  function Harness() {
    const upload = useMediaUploadController({ apiFetch, session, sessionRef })
    const value = useMediaUploads({ ...deps, ...upload })
    useEffect(() => { controller = upload }, [upload])
    useEffect(() => { result = value }, [value])
    return null
  }
  const root = createRoot(document.createElement('div'))
  try {
    act(() => root.render(<Harness />))
    const file = new File(['image'], 'valid.jpg', { type: 'image/jpeg' })
    const invalid = new File(['text'], 'invalid.txt', { type: 'text/plain' })
    const second = new File(['image'], 'second.jpg', { type: 'image/jpeg' })
    const first = result!.addFeedFiles([invalid, file, second], '2026-12-09T00:00:00Z')
    await result!.addFeedFiles([second])
    expect(apiFetch).toHaveBeenCalledTimes(1)
    expect(JSON.parse(String(apiFetch.mock.calls[0][1]?.body)).name).toBe('valid.jpg')
    await vi.waitFor(() => expect(completeUpload).toBeDefined())
    completeUpload!()
    await first
    expect(updated).toHaveLength(12)
    expect(updated.at(-1)).toMatchObject({ name: 'valid.jpg', feedCameraCapturedAt: '2026-12-09T00:00:00Z' })
    expect(controller!.mediaUploadAbort.current).toBeNull()
  } finally {
    act(() => root.unmount())
    vi.unstubAllGlobals()
    vi.clearAllMocks()
  }
})
