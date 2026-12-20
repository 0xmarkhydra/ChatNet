import { describe, expect, it, vi } from 'vitest'
import { getGroupAvatarCapability, saveGroupAvatar } from '../src/features/chat/api/avatar'

describe('group and channel avatar adapter', () => {
  it.each([
    [0, '/api/conversations/12/avatar'],
    [34, '/api/conversations/12/channels/34/avatar'],
  ] as const)('uses the correct endpoint for channel %i', async (channelId, path) => {
    const response = new Response('{}')
    const request = vi.fn(async () => response)
    expect(await getGroupAvatarCapability(request, 12, channelId)).toBe(response)
    expect(request).toHaveBeenLastCalledWith(path, { method: 'GET', cache: 'no-store' })

    const attachment = { id: 56 }
    expect(await saveGroupAvatar(request, 12, attachment, channelId)).toBe(response)
    expect(request).toHaveBeenLastCalledWith(path, {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ attachment }),
    })
    expect(request).toHaveBeenCalledTimes(2)
  })
})
