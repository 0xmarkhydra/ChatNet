// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import PostExperienceBlock from './PostExperienceBlock'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

async function render(extras: { rating: string; tip: string }, className?: string) {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  await act(async () => root.render(<PostExperienceBlock extras={extras} className={className} />))
  return { host, done: () => act(async () => { root.unmount(); host.remove() }) }
}

describe('PostExperienceBlock', () => {
  it('renders nothing without a note (a lone rating lives beside the check-in)', async () => {
    for (const extras of [{ rating: '', tip: '' }, { rating: '4', tip: '' }]) {
      const view = await render(extras)
      expect(view.host.innerHTML).toBe('')
      await view.done()
    }
  })

  it('shows the rating chip above the note with the given spacing class', async () => {
    const view = await render({ rating: '4.5', tip: 'Đến trước 8 giờ' }, 'mt-2')
    const block = view.host.querySelector('[data-slot="post-experience"]')!
    expect(block.firstElementChild?.getAttribute('data-slot')).toBe('post-rating')
    expect(block.querySelector('p')?.textContent).toContain('Đến trước 8 giờ')
    expect(block.classList.contains('mt-2')).toBe(true)
    await view.done()
  })

  it('shows only the note when there is no rating', async () => {
    const view = await render({ rating: '', tip: 'Chỉ có ghi chú' })
    expect(view.host.querySelector('[data-slot="post-rating"]')).toBeNull()
    expect(view.host.textContent).toContain('Chỉ có ghi chú')
    await view.done()
  })
})
