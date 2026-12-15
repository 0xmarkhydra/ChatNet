import { useEffect, useRef, useState } from 'react'
import { useLatest } from '../../../shared/hooks/useLatest'
import type { ApiRequest, AppDataContext } from '../../../shared/types/api'
import { assignCategory, deleteCategory, listCategories, saveCategory } from '../api/categories'
import { listConversationsByCategory } from '../api/conversations'
import { CHAT_LIST_PAGE_SIZE, type Conversation } from '../types'
export type ConversationCategory = { id: number; name: string; color: string }
export type FolderKey = 'all' | 'groups' | 'unread' | `category:${number}`
const defaultFolderKeys: FolderKey[] = ['all', 'groups', 'unread']
const folderStorageKey = (userId: number) => `chatnet:folder-order:${userId}`
function readFolderOrder(userId?: number): string[] {
 if (userId == null) return []
 try {
  const value: unknown = JSON.parse(localStorage.getItem(folderStorageKey(userId)) || '[]')
  return Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : []
 } catch { return [] }
}
export function orderedFolderKeys(saved: readonly string[], categories: readonly ConversationCategory[]): FolderKey[] {
 const keys: FolderKey[] = [...defaultFolderKeys, ...categories.map((category): FolderKey => `category:${category.id}`)]
 const remaining = new Set(keys)
 const result: FolderKey[] = []
 for (const key of saved) {
  if (remaining.delete(key as FolderKey)) result.push(key as FolderKey)
 }
 return [...result, ...remaining]
}
type Options = AppDataContext & { mergeConversations: (items: Conversation[]) => void; setCategory: (id: number, categoryId: number | null) => void; clearCategory: (categoryId: number) => void }

export function useConversationCategories({ session, sessionRef, apiFetch, mergeConversations, setCategory, clearCategory }: Options) {
 const userId = session?.user?.id
 const [folderOrderState, setFolderOrderState] = useState(() => ({ userId, order: readFolderOrder(userId) }))
 if (folderOrderState.userId !== userId) setFolderOrderState({ userId, order: readFolderOrder(userId) })
 const [categories, setCategories] = useState<ConversationCategory[]>([])
 const folderOrder = orderedFolderKeys(folderOrderState.userId === userId ? folderOrderState.order : readFolderOrder(userId), categories)
 function moveFolder(key: FolderKey, direction: -1 | 1) {
  const index = folderOrder.indexOf(key)
  const next = index + direction
  if (index < 0 || next < 0 || next >= folderOrder.length) return
  const order = [...folderOrder]
  ;[order[index], order[next]] = [order[next], order[index]]
  setFolderOrderState({ userId, order })
  if (userId != null) {
   try { localStorage.setItem(folderStorageKey(userId), JSON.stringify(order)) } catch { /* Keep the current in-memory order. */ }
  }
 }
 const [selected, setSelected] = useState<number | null>(null)
 const [items, setItems] = useState<Conversation[]>([])
 const [hasMore, setHasMore] = useState(false)
 const [loading, setLoading] = useState(false)
 const [busy, setBusy] = useState(false)
 const [error, setError] = useState('')
 const [listError, setListError] = useState('')
 const selectedRef = useRef<number | null>(null)
 const sequence = useRef(0)
 const categorySequence = useRef(0)
 const offset = useRef(0)
 const flight = useRef(false)
 const mutation = useRef(false)
 const mutationSequence = useRef(0)
 const [previousSessionId, setPreviousSessionId] = useState(session?.sessionId)
 if (session?.sessionId !== previousSessionId) {
  setPreviousSessionId(session?.sessionId)
  setSelected(null); setCategories([]); setItems([]); setHasMore(false); setLoading(false); setBusy(false); setError(''); setListError('')
 }
 const current = useRef({ apiFetch, mergeConversations, setCategory, clearCategory })
 current.current = { apiFetch, mergeConversations, setCategory, clearCategory }

 async function refreshCategories(force = false) {
  const sessionId = sessionRef.current?.sessionId
  if (!sessionId) return
  const seq = ++categorySequence.current
  try {
   const response = await listCategories(current.current.apiFetch, force)
   if (!response.ok) throw new Error('Không tải được thư mục.')
   const data = await response.json() as ConversationCategory[]
   if (sessionRef.current?.sessionId !== sessionId || seq !== categorySequence.current) return
   setCategories(data)
   if (selectedRef.current && !data.some(c => c.id === selectedRef.current)) select(null)
   setError('')
  } catch (e) {
   if (sessionRef.current?.sessionId === sessionId && seq === categorySequence.current) setError(e instanceof Error ? e.message : 'Không tải được thư mục.')
  }
 }

 async function load(more = false, force = false) {
  const category = selectedRef.current
  const sessionId = sessionRef.current?.sessionId
  if (!sessionId || category === null || (more && flight.current)) return
  const seq = ++sequence.current
  flight.current = true
  setLoading(true)
  setListError('')
  try {
   const response = await listConversationsByCategory(current.current.apiFetch, { limit: CHAT_LIST_PAGE_SIZE, category, offset: more ? offset.current : 0, force })
   if (!response.ok) throw new Error('Không tải được hội thoại trong thư mục.')
   const data = await response.json() as Conversation[]
   if (sessionRef.current?.sessionId !== sessionId || seq !== sequence.current || category !== selectedRef.current) return
   offset.current = (more ? offset.current : 0) + data.length
   setHasMore(data.length === CHAT_LIST_PAGE_SIZE)
   setItems(previous => more ? [...previous, ...data.filter(c => !previous.some(p => p.id === c.id))] : data)
   current.current.mergeConversations(data)
  } catch (e) {
   if (sessionRef.current?.sessionId === sessionId && seq === sequence.current && category === selectedRef.current) setListError(e instanceof Error ? e.message : 'Không tải được hội thoại.')
  } finally {
   if (seq === sequence.current) { flight.current = false; setLoading(false) }
  }
 }

 function select(id: number | null) {
  ++sequence.current
  selectedRef.current = id
  offset.current = 0
  flight.current = false
  setSelected(id)
  setItems([])
  setHasMore(false)
  setListError('')
  setLoading(false)
  if (id !== null) void load()
 }

 async function write(send: (request: ApiRequest) => Promise<Response>, apply: (data: unknown) => void) {
  if (mutation.current) return false
  const sessionId = sessionRef.current?.sessionId
  if (!sessionId) return false
  mutation.current = true
  const writeSequence = ++mutationSequence.current
  setBusy(true)
  setError('')
  try {
   const response = await send(current.current.apiFetch)
   const data = await response.json()
   if (sessionRef.current?.sessionId !== sessionId) return false
   if (!response.ok) throw new Error(data.error || 'Không lưu được thư mục.')
   ++categorySequence.current
   apply(data)
   return true
  } catch (e) {
   if (sessionRef.current?.sessionId === sessionId) setError(e instanceof Error ? e.message : 'Không lưu được thư mục. Hãy tải lại để kiểm tra.')
   return false
  } finally {
   if (writeSequence === mutationSequence.current) {
    mutation.current = false
    if (sessionRef.current?.sessionId === sessionId) setBusy(false)
   }
  }
 }

 function save(value: Omit<ConversationCategory, 'id'>, id?: number) {
  return write(request => saveCategory(request, value, id), data => {
   const category = data as ConversationCategory
   setCategories(previous => [...previous.filter(c => c.id !== category.id), category].sort((a,b) => a.name.localeCompare(b.name,'vi')))
  })
 }
 function remove(id: number) {
  return write(request => deleteCategory(request, id), () => {
   setCategories(previous => previous.filter(c => c.id !== id))
   if (selectedRef.current === id) select(null)
   // Only locally loaded conversations need updating; the server cascades the assignments.
   current.current.clearCategory(id)
   if (selectedRef.current !== null) void load(false, true)
  })
 }
 function applyAssignment(id: number, categoryId: number | null) {
  current.current.setCategory(id, categoryId)
  if (selectedRef.current !== null) void load(false, true)
 }
 function assign(id: number, categoryId: number | null) {
  return write(request => assignCategory(request, id, categoryId), () => {
   applyAssignment(id, categoryId)
  })
 }
 function removeClearedConversation(id: number) {
  setItems(current => current.filter(item => item.id !== id))
  if (selectedRef.current !== null) void load(false, true)
 }
 function refreshFiltered() { if (selectedRef.current !== null) void load() }

 function discardPendingReads() { ++sequence.current; ++categorySequence.current }
 const lifecycle = useLatest({ refreshCategories, discardPendingReads })

 useEffect(() => {
  const { refreshCategories, discardPendingReads } = lifecycle.current
  discardPendingReads()
  ++mutationSequence.current
  mutation.current = false
  selectedRef.current = null
  offset.current = 0
  flight.current = false
  if (session?.sessionId) void refreshCategories()
  return discardPendingReads
 }, [session?.sessionId, lifecycle])

 return { categories, folderOrder, moveFolder, selected, select, items, hasMore, loading, busy, error, listError, load, save, remove, assign, refreshCategories, refreshFiltered, removeClearedConversation, applyAssignment }
}