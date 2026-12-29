/** The quick "Bilingual view" switch in the chat translation popover.
 * Per conversation and per account, saved on this device. When it is on, every translated
 * message shows the translation with the original right below, whatever the length.
 * Saving the conversation's full translation settings clears it, so those settings decide again. */
import { useSyncExternalStore } from 'react'

type Stored = Record<string, true>

const key = (userId: number) => `chatnet-bilingual-view:${userId}`
const listeners = new Set<() => void>()
let cache: { userId: number; raw: string | null; value: Stored } | null = null

function read(userId: number): Stored {
  let raw: string | null = null
  try { raw = localStorage.getItem(key(userId)) } catch { raw = null }
  if (cache && cache.userId === userId && cache.raw === raw) return cache.value
  let value: Stored = {}
  try {
    const parsed: unknown = raw ? JSON.parse(raw) : {}
    if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
      value = Object.fromEntries(Object.entries(parsed).filter(([id, on]) => /^\d+$/.test(id) && on === true)) as Stored
    }
  } catch { value = {} }
  cache = { userId, raw, value }
  return value
}

function write(userId: number, value: Stored) {
  try {
    if (Object.keys(value).length) localStorage.setItem(key(userId), JSON.stringify(value))
    else localStorage.removeItem(key(userId))
  } catch {
    return
  }
  listeners.forEach(listener => listener())
}

export function isBilingualView(userId: number, conversationId: number) {
  return read(userId)[String(conversationId)] === true
}

export function setBilingualView(userId: number, conversationId: number, on: boolean) {
  const next = { ...read(userId) }
  if (on) next[String(conversationId)] = true
  else delete next[String(conversationId)]
  write(userId, next)
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  const onStorage = (event: StorageEvent) => { if (event.key?.startsWith('chatnet-bilingual-view:')) listener() }
  window.addEventListener('storage', onStorage)
  return () => { listeners.delete(listener); window.removeEventListener('storage', onStorage) }
}

export function useBilingualView(userId: number | undefined, conversationId: number | null | undefined) {
  return useSyncExternalStore(subscribe,
    () => userId !== undefined && conversationId != null && isBilingualView(userId, conversationId),
    () => false)
}
