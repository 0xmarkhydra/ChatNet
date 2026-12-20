// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import type { Session } from '../../../shared/types/session'
import { useMediaUploadController } from './useMediaUploads'

const { presign, put } = vi.hoisted(() => ({ presign: vi.fn(), put: vi.fn() }))
vi.mock('../api/media', () => ({ presignUpload: presign, relayUpload: vi.fn() }))
vi.mock('../lib/mediaUpload', () => ({ uploadPresignedFile: put }))
const session: Session = { token: 'test', sessionId: 's1', user: { id: 1, username: 'a', displayName: 'A', email: 'a@example.invalid' } }
const ticket = () => Response.json({ uploadUrl: 'https://example.invalid/upload', storageRef: 'file-1', downloadUrl: 'https://example.invalid/download', kind: 'image' })
function deferred<T>() {
  let resolve!: (value: T) => void
  const promise = new Promise<T>(r => { resolve = r })
  return { promise, resolve }
}

it('keeps one cross-feature upload lock, aborts safely and permits a new upload', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  const sessionRef = { current: session }
  const apiFetch = vi.fn()
  let state!: ReturnType<typeof useMediaUploadController>
  function Probe() { state = useMediaUploadController({ apiFetch, session, sessionRef }); return null }
  const file = new File(['abc'], 'image.png', { type: 'image/png' })
  const pending = deferred<Response>()
  presign.mockReturnValueOnce(pending.promise)
  try {
    await act(async () => root.render(<Probe />))
    let outcome!: Promise<unknown>
    await act(async () => {
      outcome = state.uploadMediaFiles([file], 'story').catch(error => error)
    })
    expect(state.mediaUploading).toBe('story')
    expect(state.mediaUploadProgress).toEqual({ loaded: 0, total: 3 })
    expect(state.uploadStatus.progress).toEqual({ loaded: 0, total: 3 })
    await expect(state.uploadMediaFiles([file], 'profile')).rejects.toThrow()
    expect(presign).toHaveBeenCalledOnce()
    const signal = state.mediaUploadAbort.current!.signal
    await act(async () => {
      state.resetMediaUpload()
      pending.resolve(ticket())
      await outcome
    })
    expect(signal.aborted).toBe(true)
    expect(await outcome).toMatchObject({ name: 'AbortError' })
    expect(put).not.toHaveBeenCalled()
    expect(state.mediaUploading).toBeNull()
    expect(state.mediaUploadProgress).toBeNull()
    expect(state.mediaUploadAbort.current).toBeNull()

    presign.mockResolvedValueOnce(ticket())
    put.mockImplementationOnce(async (_url, _file, _type, _signal, progress) => progress(3))
    await act(async () => {
      expect(await state.uploadMediaFiles([file], 'profile')).toMatchObject([{ storageRef: 'file-1', name: 'image.png' }])
    })
    expect(state.mediaUploading).toBeNull()
    expect(state.mediaUploadProgress).toBeNull()
    expect(presign).toHaveBeenCalledTimes(2)
    expect(put).toHaveBeenCalledOnce()
  } finally {
    await act(async () => root.unmount())
    vi.clearAllMocks()
    vi.unstubAllGlobals()
  }
})

it('aborts a pending transport on unmount and ignores its late presign response', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  const sessionRef = { current: session }
  const apiFetch = vi.fn()
  let state!: ReturnType<typeof useMediaUploadController>
  function Probe() { state = useMediaUploadController({ apiFetch, session, sessionRef }); return null }
  const pending = deferred<Response>()
  presign.mockReturnValueOnce(pending.promise)
  let unmounted = false
  try {
    await act(async () => root.render(<Probe />))
    let outcome!: Promise<unknown>
    await act(async () => {
      outcome = state.uploadMediaFiles([new File(['x'], 'x.png', { type: 'image/png' })], 'feed').catch(error => error)
    })
    const signal = state.mediaUploadAbort.current!.signal
    await act(async () => root.unmount())
    unmounted = true
    expect(signal.aborted).toBe(true)
    await act(async () => { pending.resolve(ticket()); await outcome })
    expect(await outcome).toMatchObject({ name: 'AbortError' })
    expect(put).not.toHaveBeenCalled()
    expect(state.mediaUploadAbort.current).toBeNull()
  } finally {
    if (!unmounted) await act(async () => root.unmount())
    vi.clearAllMocks()
    vi.unstubAllGlobals()
  }
})

it('cancels the previous session upload without clearing a new session upload', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  const other: Session = { ...session, sessionId: 's2' }
  const sessionRef = { current: session }
  const apiFetch = vi.fn()
  let state!: ReturnType<typeof useMediaUploadController>
  function Probe({ current }: { current: Session }) {
    state = useMediaUploadController({ apiFetch, session: current, sessionRef })
    return null
  }
  const file = new File(['abc'], 'image.png', { type: 'image/png' })
  const oldTicket = deferred<Response>()
  const newTicket = deferred<Response>()
  presign.mockReturnValueOnce(oldTicket.promise).mockReturnValueOnce(newTicket.promise)
  try {
    await act(async () => root.render(<Probe current={session} />))
    let old!: Promise<unknown>
    await act(async () => { old = state.uploadMediaFiles([file], 'story').catch(error => error) })
    const oldSignal = state.mediaUploadAbort.current!.signal
    sessionRef.current = other
    await act(async () => root.render(<Probe current={other} />))
    expect(oldSignal.aborted).toBe(true)
    expect(state.mediaUploading).toBeNull()
    let current!: Promise<unknown>
    await act(async () => { current = state.uploadMediaFiles([file], 'profile').catch(error => error) })
    const currentSignal = state.mediaUploadAbort.current!.signal
    await act(async () => { oldTicket.resolve(ticket()); await old })
    expect(await old).toMatchObject({ name: 'AbortError' })
    expect(put).not.toHaveBeenCalled()
    expect(state.mediaUploading).toBe('profile')
    expect(state.uploadStatus.progress).toEqual({ loaded: 0, total: 3 })
    expect(currentSignal.aborted).toBe(false)
    await act(async () => { state.uploadStatus.onCancel(); newTicket.resolve(ticket()); await current })
    expect(currentSignal.aborted).toBe(true)
    expect(state.uploadStatus.progress).toBeNull()
    expect(await current).toMatchObject({ name: 'AbortError' })
    expect(state.mediaUploading).toBeNull()
    expect(state.mediaUploadProgress).toBeNull()
    expect(state.mediaUploadAbort.current).toBeNull()
  } finally {
    await act(async () => root.unmount())
    vi.clearAllMocks()
    vi.unstubAllGlobals()
  }
})

it('releases local previews of finished chat files when another file in the batch fails', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const created: string[] = []
  const revoked: string[] = []
  vi.stubGlobal('URL', Object.assign(Object.create(URL), {
    createObjectURL: () => { const url = `blob:preview-${created.length}`; created.push(url); return url },
    revokeObjectURL: (url: string) => { revoked.push(url) },
  }))
  const root = createRoot(document.createElement('div'))
  const sessionRef = { current: session }
  let state!: ReturnType<typeof useMediaUploadController>
  function Probe() { state = useMediaUploadController({ apiFetch: vi.fn(), session, sessionRef }); return null }
  const ok = new File(['ok'], 'ok.png', { type: 'image/png' })
  const bad = new File(['bad'], 'bad.png', { type: 'image/png' })
  presign.mockImplementation(async () => ticket())
  put.mockImplementation(async (_url, file: File) => {
    if (file.name === 'bad.png') {
      await new Promise(resolve => setTimeout(resolve, 5))
      throw new Error('upload failed')
    }
  })
  try {
    await act(async () => root.render(<Probe />))
    let error: unknown
    await act(async () => {
      error = await state.uploadMediaFiles([ok, bad], 'chat').catch(reason => reason)
    })
    expect(error).toMatchObject({ message: 'upload failed' })
    expect(created).toEqual(['blob:preview-0'])
    expect(revoked).toEqual(created)
    expect(state.mediaUploading).toBeNull()
  } finally {
    await act(async () => root.unmount())
    presign.mockReset()
    put.mockReset()
    vi.unstubAllGlobals()
  }
})
