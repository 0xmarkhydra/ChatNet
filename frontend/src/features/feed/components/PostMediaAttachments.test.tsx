// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import PostMediaAttachments from './PostMediaAttachments'
import type { Post } from '../types'

const mocks = vi.hoisted(() => ({ render: vi.fn(), open: vi.fn() }))
vi.mock('./PostMediaRouteProvider', () => ({ useOpenPostMedia: () => mocks.open }))
vi.mock('../../../shared/ui/MediaAttachmentsView', async () => {
  const { memo } = await import('react')
  return { default: memo(function Media({ onImageClick }: { onImageClick: (index: number) => void }) {
    mocks.render()
    return <button onClick={() => onImageClick(1)}>Open media</button>
  }) }
})
it('does not render unchanged media on reactions, but opens the latest post and updates changed attachments', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  const attachments = [
    { kind: 'file', name: 'notes', storageRef: 'notes', url: '/notes' },
    { kind: 'image', name: 'photo', storageRef: 'photo', url: '/photo' },
  ] as Post['attachments']
  let post = { id: 1, author: 'peer', likes: 0, liked: false, attachments } as Post
  const render = () => act(async () => root.render(<PostMediaAttachments post={post} />))
  try {
    await render()
    expect(mocks.render).toHaveBeenCalledTimes(1)
    for (let i = 1; i <= 20; i++) {
      post = { ...post, likes: i, liked: true }
      await render()
    }
    expect(mocks.render).toHaveBeenCalledTimes(1)
    await act(async () => host.querySelector('button')!.click())
    expect(mocks.open).toHaveBeenLastCalledWith(post, 0)
    post = { ...post, attachments: [{ kind: 'image', name: 'first', storageRef: 'first', url: '/first' }, attachments![1]] as Post['attachments'] }
    await render()
    expect(mocks.render).toHaveBeenCalledTimes(2)
    await act(async () => host.querySelector('button')!.click())
    expect(mocks.open).toHaveBeenLastCalledWith(post, 1)
  } finally { await act(async () => root.unmount()); vi.unstubAllGlobals() }
})
