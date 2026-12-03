// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import type { Message } from '../types'
import { useChatPanelState } from './useChatPanelState'

describe('Chat share dialog ownership', () => {
  it('keeps the newer dialog open after a stale close and clears it on account change', async () => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const host = document.createElement('div')
    const root = createRoot(host)
    let state!: ReturnType<typeof useChatPanelState>
    function Probe({ sessionId, chatVisible }: { sessionId: string; chatVisible: boolean }) {
      state = useChatPanelState({ sessionId, chatVisible })
      return null
    }
    const render = (sessionId: string, chatVisible = true) =>
      act(async () => root.render(<Probe sessionId={sessionId} chatVisible={chatVisible} />))
    try {
      await render('first')
      await act(async () => {
        state.setActiveConversationId(12)
        state.setChannelSelection({ conversationId: 12, channelId: 3 })
      })
      expect(state.selectedChannelId).toBe(3)
      await act(async () => state.openPostShare('/alice/post/42'))
      const oldTarget = state.shareTarget!
      await act(async () => state.openMessageForward({ id: 7 } as Message))
      await act(async () => state.dismissShareTarget(oldTarget))
      expect(state.shareTarget).toMatchObject({ kind: 'message', message: { id: 7 } })
      await act(async () => state.setMessageActionId(7))
      await render('first', false)
      expect(state.messageActionId).toBeNull()
      expect(state.shareTarget?.kind).toBe('message')
      await render('second')
      expect(state.shareTarget).toBeNull()
      expect(state.activeConversationId).toBeNull()
      expect(state.selectedChannelId).toBe(0)
    } finally {
      await act(async () => root.unmount())
      vi.unstubAllGlobals()
    }
  })
})
