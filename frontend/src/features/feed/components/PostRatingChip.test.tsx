// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import PostRatingChip from './PostRatingChip'

vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)

function chipClass(rating: string) {
  const host = document.createElement('div')
  const root = createRoot(host)
  act(() => root.render(<PostRatingChip rating={rating} />))
  const value = host.querySelector('[data-slot="post-rating"]')!.className
  act(() => root.unmount())
  return value
}

it('colours the chip by score', () => {
  expect(chipClass('4.5')).toContain('text-success')
  expect(chipClass('3')).toContain('text-warning')
  expect(chipClass('2.5')).toContain('text-danger')
})
