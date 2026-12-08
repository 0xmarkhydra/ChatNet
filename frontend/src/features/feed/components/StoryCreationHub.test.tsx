// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import StoryCreationHub from './StoryCreationHub'
import type { StoryDraft } from '../types'

const storage = vi.hoisted(() => ({ listStoryDraftKeys: vi.fn(), loadStoryDraft: vi.fn(), deleteStoryDraft: vi.fn() }))
vi.mock('../lib/storyDraftStorage', () => storage)
let root: Root
let host: HTMLDivElement
let resume: ReturnType<typeof vi.fn<(draft: import('./StoryDraftList').SavedStoryDraft) => void>>
let media: ReturnType<typeof vi.fn<() => void>>
let text: ReturnType<typeof vi.fn<() => void>>
const draft = (value: string, draftUpdatedAt?: string): StoryDraft => ({kind:'text', input:{text:value, background:'berry'}, draftUpdatedAt})
const mount = () => act(async () => root.render(<StoryCreationHub owner="account" busy={false} onClose={vi.fn()} onResume={resume} onMedia={media} onText={text}/>))
const button = (label: string) => [...host.querySelectorAll('button')].find(node => node.textContent?.trim() === label)
beforeEach(() => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  Object.defineProperty(HTMLDialogElement.prototype,'showModal',{configurable:true,value:vi.fn()})
  Object.defineProperty(HTMLDialogElement.prototype,'close',{configurable:true,value:vi.fn()})
  storage.listStoryDraftKeys.mockReset().mockResolvedValue([])
  storage.loadStoryDraft.mockReset()
  storage.deleteStoryDraft.mockReset().mockResolvedValue(undefined)
  vi.spyOn(window,'confirm').mockReturnValue(true)
  host=document.createElement('div');document.body.append(host);root=createRoot(host)
  resume=vi.fn();media=vi.fn();text=vi.fn()
})
afterEach(async () => { await act(async () => root.unmount());host.remove();vi.restoreAllMocks();vi.unstubAllGlobals() })
describe('StoryCreationHub', () => {
  it('automatically loads drafts, shows empty state, and keeps both creation choices available', async () => {
    await mount()
    expect(storage.listStoryDraftKeys).toHaveBeenCalledWith('account')
    expect(host.textContent).toContain('Chưa có bản nháp')
    const choices=host.querySelectorAll<HTMLButtonElement>('[role=group] button')
    expect(choices).toHaveLength(2)
    await act(async () => choices[0].click())
    await act(async () => choices[1].click())
    expect(media).toHaveBeenCalledOnce()
    expect(text).toHaveBeenCalledOnce()
  })
  it('shows a loading state and offers retry if storage fails', async () => {
    let reject!: (reason: Error) => void
    storage.listStoryDraftKeys.mockImplementationOnce(() => new Promise((_,no) => {reject=no}))
    await mount()
    expect(host.querySelector('[role=status]')).not.toBeNull()
    await act(async () => reject(new Error('unavailable')))
    expect(host.querySelector('[role=alert]')).not.toBeNull()
    await act(async () => button('Thử lại')?.click())
    expect(host.textContent).toContain('Chưa có bản nháp')
  })
  it('sorts known dates, keeps legacy drafts, and resumes or deletes only the selected draft', async () => {
    storage.listStoryDraftKeys.mockResolvedValue(['account:old','account:legacy','account:new'])
    storage.loadStoryDraft.mockImplementation(async (key: string) => key.endsWith('new') ? draft('Newest','2026-12-08T10:00:00Z') : key.endsWith('old') ? draft('Older','2026-12-07T10:00:00Z') : draft('Legacy'))
    await mount()
    const rows=host.querySelectorAll('li')
    expect(rows).toHaveLength(3)
    expect(rows[0].textContent).toContain('Newest')
    expect(rows[2].textContent).toContain('Legacy')
    await act(async () => rows[0].querySelector<HTMLButtonElement>('button')!.click())
    expect(resume).toHaveBeenCalledWith(expect.objectContaining({storageKey:'account:new'}))
    await act(async () => rows[1].querySelector<HTMLButtonElement>('button[aria-label="Xóa bản nháp"]')!.click())
    expect(storage.deleteStoryDraft).toHaveBeenCalledWith('account:old')
    expect(host.querySelectorAll('li')).toHaveLength(2)
  })
})
