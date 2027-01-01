// @vitest-environment jsdom
import { act } from 'react'
import { createRoot, type Root } from 'react-dom/client'
import { afterEach, beforeEach, expect, it, vi } from 'vitest'
import ProfileQr from './ProfileQr'

const generateQr = vi.hoisted(() => vi.fn())
vi.mock('qrcode', () => ({ default: { toDataURL: generateQr } }))
vi.mock('qr-scanner', () => ({ default: class {} }))

let host: HTMLDivElement
let root: Root
let dialogDescriptor: PropertyDescriptor | undefined

beforeEach(() => {
  Object.assign(globalThis, { IS_REACT_ACT_ENVIRONMENT: true })
  host = document.createElement('div')
  document.body.appendChild(host)
  root = createRoot(host)
  generateQr.mockReset()
  dialogDescriptor = Object.getOwnPropertyDescriptor(HTMLDialogElement.prototype, 'showModal')
  Object.defineProperty(HTMLDialogElement.prototype, 'showModal', { configurable: true, value: vi.fn() })
})

afterEach(async () => {
  await act(async () => root.unmount())
  host.remove()
  if (dialogDescriptor) Object.defineProperty(HTMLDialogElement.prototype, 'showModal', dialogDescriptor)
  else Reflect.deleteProperty(HTMLDialogElement.prototype, 'showModal')
})

async function renderQr(username: string) {
  const url = 'https://example.com/?connect=' + username
  await act(async () => root.render(<ProfileQr username={username} displayName={username}
    url={url} initialMode="mine" onClose={vi.fn()} onConnect={vi.fn()} />))
}

it('hides the previous profile QR and download while the next one loads', async () => {
  let finish: (value: string) => void = () => {}
  generateQr.mockResolvedValueOnce('data:image/png;base64,old')
    .mockImplementationOnce(() => new Promise<string>(resolve => { finish = resolve }))
  await renderQr('old-user')
  expect(host.querySelector('img')?.getAttribute('src')).toContain('old')
  await renderQr('new-user')
  expect(host.querySelector('img')).toBeNull()
  expect(host.querySelector('a[download]')).toBeNull()
  expect(host.querySelector<HTMLButtonElement>('.connection-actions button')?.disabled).toBe(true)
  await act(async () => finish('data:image/png;base64,new'))
  expect(host.querySelector('img')?.getAttribute('src')).toContain('new')
  expect(host.querySelector('a[download]')?.getAttribute('download')).toBe('chatnet-new-user.png')
})

it('ignores a late result after the active profile changes', async () => {
  let finishOld: (value: string) => void = () => {}
  generateQr.mockImplementationOnce(() => new Promise<string>(resolve => { finishOld = resolve }))
    .mockResolvedValueOnce('data:image/png;base64,current')
  await renderQr('old-user')
  await renderQr('current-user')
  expect(host.querySelector('img')?.getAttribute('src')).toContain('current')
  await act(async () => finishOld('data:image/png;base64,stale'))
  expect(host.querySelector('img')?.getAttribute('src')).toContain('current')
})
