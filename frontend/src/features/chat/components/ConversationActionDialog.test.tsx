// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import ConversationActionDialog from './ConversationActionDialog'
import type { Conversation } from '../types'

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true

it.each([['1 giờ', 60], ['4 giờ', 240], ['24 giờ', 1440], ['7 ngày', 10080], ['Vô thời hạn', undefined]] as const)(
  'opens a single mute menu and selects %s', (label, minutes) => {
    const host = document.createElement('div')
    document.body.append(host)
    const root = createRoot(host)
    const room = { id: 7, name: 'Nhóm', type: 'group', muted: false } as Conversation
    const mute = vi.fn(async () => {})
    const close = vi.fn()
    try {
      act(() => root.render(<ConversationActionDialog
        activeConversationAction={room} conversationMenuPosition={null} pinBusy={false}
        notificationBusy={false} historyActionBusy={false} clearSelectedConversationHistory={vi.fn(async () => {})}
        categoryBusy={false} categories={[]} onAssignCategory={vi.fn(async () => true)}
        onToggleNotifications={mute} setConversationActionId={close} toggleConversationPin={vi.fn(async () => {})} />))
      const buttons = (name: string) => [...host.querySelectorAll('button')].filter(item => item.textContent === name)
      expect(buttons('Tắt thông báo')).toHaveLength(1)
      expect(buttons('Tắt theo thời hạn')).toHaveLength(0)
      expect(buttons(label)).toHaveLength(0)
      act(() => buttons('Tắt thông báo')[0].click())
      expect(mute).not.toHaveBeenCalled()
      expect(close).not.toHaveBeenCalled()
      expect(buttons('Tắt thông báo')[0].getAttribute('aria-expanded')).toBe('true')
      act(() => buttons(label)[0].click())
      expect(mute).toHaveBeenCalledTimes(1)
      if (minutes === undefined) expect(mute).toHaveBeenCalledWith(room)
      else expect(mute).toHaveBeenCalledWith(room, minutes)
      expect(close).toHaveBeenCalledWith(null)
    } finally {
      act(() => root.unmount())
      host.remove()
    }
  },
)


it.each([null, { x: 20, y: 30 }])('offers pin, notification and folder actions (%j)', async position => {
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const room = { id: 7, name: 'Nhóm', type: 'group', categoryId: 4, muted: true } as Conversation
  const togglePin = vi.fn(async () => {})
  const mute = vi.fn(async () => {})
  const assign = vi.fn(async () => true)
  const close = vi.fn()
  try {
    act(() => root.render(<ConversationActionDialog
      activeConversationAction={room} conversationMenuPosition={position} pinBusy={false}
      notificationBusy={false} historyActionBusy={false} clearSelectedConversationHistory={vi.fn(async () => {})} categoryBusy={false} categories={[{ id: 4, name: 'Công việc', color: 'blue' }]}
      onAssignCategory={assign} onToggleNotifications={mute}
      setConversationActionId={close} toggleConversationPin={togglePin} />))
    const button = (name: string) => [...host.querySelectorAll('button')].find(item => item.textContent === name)!
    act(() => button('Bật thông báo').click())
    expect(mute).toHaveBeenCalledWith(room)
    act(() => button('Ghim cuộc trò chuyện').click())
    expect(togglePin).toHaveBeenCalledWith(room)
    act(() => button('Chuyển vào thư mục').click())
    expect(button('Công việc').getAttribute('aria-pressed')).toBe('true')
    await act(async () => button('Không thuộc thư mục').click())
    expect(assign).toHaveBeenCalledWith(7, null)
    expect(close).toHaveBeenCalledWith(null)
  } finally {
    act(() => root.unmount())
    host.remove()
  }
})