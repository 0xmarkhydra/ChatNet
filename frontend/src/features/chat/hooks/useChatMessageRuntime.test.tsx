// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { useChatMessageRuntime } from './useChatMessageRuntime'

it('preserves delivery refs across rerenders and resets them at the keyed session boundary', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const root = createRoot(document.createElement('div'))
  let runtime!: ReturnType<typeof useChatMessageRuntime>
  function Probe() { runtime = useChatMessageRuntime(); return null }
  try {
    act(() => root.render(<Probe key="A" />))
    const first = runtime
    const draft = { text: 'message', attachments: [] }
    const pending = { sessionId: 'A', conversationId: 3, signature: 'sig', clientId: 'client-1', draft }
    act(() => {
      runtime.pendingSend.current = pending
      runtime.messageReceipts.current.set('client-1', null)
      runtime.resetMessageChanges(new Set([7]))
      runtime.setMessageScrollAtBottom(false)
      runtime.sendingRef.current = true
      runtime.ownSendScrollConversation.current = 3
      runtime.setMessageSending(true)
    })
    act(() => root.render(<Probe key="A" />))
    expect(runtime.pendingSend).toBe(first.pendingSend)
    expect(runtime.pendingSend.current).toBe(pending)
    expect(runtime.messageReceipts.current.has('client-1')).toBe(true)
    expect(runtime.messageChanges.current).toEqual(new Set([7]))
    expect(runtime.messageScrollAtBottom.current).toBe(false)
    expect(runtime.sendingRef.current).toBe(true)
    expect(runtime.ownSendScrollConversation.current).toBe(3)
    expect(runtime.messageSending).toBe(true)

    act(() => root.render(<Probe key="B" />))
    act(() => root.render(<Probe key="A" />))
    expect(runtime.pendingSend).not.toBe(first.pendingSend)
    expect(runtime.pendingSend.current).toBeNull()
    expect(runtime.messageReceipts.current.size).toBe(0)
    expect(runtime.messageChanges.current.size).toBe(0)
    expect(runtime.messageScrollAtBottom.current).toBe(true)
    expect(runtime.sendingRef.current).toBe(false)
    expect(runtime.ownSendScrollConversation.current).toBeNull()
    expect(runtime.messageSending).toBe(false)
  } finally {
    act(() => root.unmount())
    vi.unstubAllGlobals()
  }
})