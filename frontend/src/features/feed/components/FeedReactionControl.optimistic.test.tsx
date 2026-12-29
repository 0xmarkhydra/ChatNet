// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import FeedReactionControl from './FeedReactionControl'

afterEach(() => vi.unstubAllGlobals())

it('shows an immediate reaction switch without inflating total likes, and restores server state on failure', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  let reject!: (reason: Error) => void
  const react = vi.fn(() => new Promise<void>((_, fail) => { reject = fail }))
  const button = () => host.querySelector<HTMLButtonElement>('.feed-post-like')!
  try {
    act(() => root.render(<FeedReactionControl
      post={{ id: 1, liked: true, myReaction: '👍', likes: 4 }}
      showCount busy={false} react={react} />))
    expect(button().textContent).toContain('4')
    act(() => button().click())
    await act(async () => { await Promise.resolve() })
    expect(button().getAttribute('aria-pressed')).toBe('false')
    expect(button().textContent).toContain('3')
    expect(react).toHaveBeenCalledTimes(1)
    act(() => button().click())
    expect(react).toHaveBeenCalledTimes(1)
    await act(async () => reject(new Error('Server error')))
    expect(button().getAttribute('aria-pressed')).toBe('true')
    expect(button().textContent).toContain('4')
  } finally { act(() => root.unmount()) }
})

it('avoids double-decrement when the shared feed already applied an unlike preview', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  let reject!: (reason: Error) => void
  const react = vi.fn(() => new Promise<void>((_, fail) => { reject = fail }))
  try {
    act(() => root.render(<FeedReactionControl post={{
      id: 7, liked: false, myReaction: '❤️', likes: 2,
    }} busy={false} showCount react={react} />))
    const button = host.querySelector<HTMLButtonElement>('.feed-post-like')!
    act(() => button.click())
    expect(button.getAttribute('aria-pressed')).toBe('false')
    expect(button.textContent).toContain('2')
    await act(async () => reject(new Error('Network failure')))
    expect(button.textContent).toContain('2')
  } finally { act(() => root.unmount()) }
})
it('rolls back to newer authoritative reaction props and allows one explicit retry', async () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  const root = createRoot(host)
  let reject!: (reason: Error) => void
  let resolve!: () => void
  const react = vi.fn()
    .mockImplementationOnce(() => new Promise<void>((_, fail) => { reject = fail }))
    .mockImplementationOnce(() => new Promise<void>(done => { resolve = done }))
  const button = () => host.querySelector<HTMLButtonElement>('.feed-post-like')!
  const render = (post: { id: number; liked: boolean; myReaction: string; likes: number }) =>
    root.render(<FeedReactionControl post={post} showCount busy={false} react={react} />)
  const newer = { id: 7, liked: true, myReaction: '❤️', likes: 7 }
  try {
    act(() => render({ id: 7, liked: true, myReaction: '👍', likes: 4 }))
    act(() => button().click())
    expect(button().getAttribute('aria-pressed')).toBe('false')
    expect(button().textContent).toContain('3')
    act(() => render(newer))
    await act(async () => reject(new Error('Rejected')))
    expect(button().getAttribute('aria-pressed')).toBe('true')
    expect(button().dataset.reactionTone).toBe('heart')
    expect(button().textContent).toContain('7')
    expect(button().disabled).toBe(false)
    expect(react).toHaveBeenCalledTimes(1)

    act(() => button().click())
    act(() => button().click())
    expect(react).toHaveBeenNthCalledWith(2, newer, '❤️')
    expect(react).toHaveBeenCalledTimes(2)
    expect(button().textContent).toContain('6')
    act(() => render({ ...newer, liked: false, myReaction: '', likes: 6 }))
    await act(async () => resolve())
    expect(button().getAttribute('aria-pressed')).toBe('false')
    expect(button().textContent).toContain('6')
    expect(button().disabled).toBe(false)
  } finally { act(() => root.unmount()) }
})
