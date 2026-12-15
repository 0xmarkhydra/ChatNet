// @vitest-environment jsdom
import { createRef, useState, type Ref } from 'react'
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, describe, expect, it } from 'vitest'
import { SearchField } from './search-field'

let root: Root
let host: HTMLDivElement

function Harness({ size, inputRef }: { size?: 'default' | 'sm'; inputRef?: Ref<HTMLInputElement> }) {
  const [value, setValue] = useState('')
  return <SearchField ref={inputRef} aria-label="Tìm thử" placeholder="Tìm…" size={size} value={value} onValueChange={setValue} className="max-w-xs" />
}

beforeEach(() => {
  (globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true
  host = document.createElement('div')
  document.body.append(host)
  root = createRoot(host)
})

afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
})

describe('SearchField', () => {
  it('returns focus to the search input after using the focused clear button', async () => {
    const inputRef = createRef<HTMLInputElement>()
    await act(async () => root.render(<><input aria-label="Adjacent" defaultValue="unchanged" /><Harness inputRef={inputRef} /></>))
    const input = host.querySelector('input[type=search]') as HTMLInputElement
    const adjacent = host.querySelector<HTMLInputElement>('input[aria-label=Adjacent]')!
    expect(inputRef.current).toBe(input)
    expect(host.querySelector('button')).toBeNull()
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
    await act(async () => {
      setter.call(input, 'ghế')
      input.dispatchEvent(new Event('input', { bubbles: true }))
    })
    expect(input.value).toBe('ghế')
    const clear = host.querySelector('button[aria-label="Xóa từ khóa"]') as HTMLButtonElement
    expect(clear).not.toBeNull()
    await act(async () => clear.focus())
    expect(document.activeElement).toBe(clear)
    await act(async () => clear.click())
    expect(input.value).toBe('')
    expect(host.querySelector('button')).toBeNull()
    expect(document.activeElement).toBe(input)

    await act(async () => {
      setter.call(input, 'bàn')
      input.dispatchEvent(new Event('input', { bubbles: true }))
    })
    expect(input.value).toBe('bàn')
    expect(adjacent.value).toBe('unchanged')
  })

  it('does not move focus from a neighboring field when clear is clicked programmatically', async () => {
    await act(async () => root.render(<><input aria-label="Adjacent" /><Harness /></>))
    const input = host.querySelector<HTMLInputElement>('input[type=search]')!
    const adjacent = host.querySelector<HTMLInputElement>('input[aria-label=Adjacent]')!
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!
    await act(async () => {
      setter.call(input, 'ghế')
      input.dispatchEvent(new Event('input', { bubbles: true }))
      adjacent.focus()
    })
    const clear = host.querySelector<HTMLButtonElement>('button[aria-label="Xóa từ khóa"]')!
    await act(async () => clear.click())
    expect(input.value).toBe('')
    expect(document.activeElement).toBe(adjacent)
  })

  it('applies the caller width class and the size token to the wrapper', async () => {
    await act(async () => root.render(<Harness size="sm" />))
    const field = host.querySelector('[data-slot="search-field"]') as HTMLElement
    expect(field.className).toContain('max-w-xs')
    expect(field.className).toContain('h-control-md')
    expect(host.querySelector('input')?.getAttribute('aria-label')).toBe('Tìm thử')
  })
})
