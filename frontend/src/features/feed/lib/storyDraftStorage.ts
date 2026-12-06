import type { StoryDraft } from '../types'

async function transact<T>(key: string, operation: 'get' | 'put' | 'delete', draft?: StoryDraft): Promise<T> {
  const db = await new Promise<IDBDatabase>((resolve, reject) => {
    const request = indexedDB.open('chatnet-story-drafts', 1)
    request.onupgradeneeded = () => request.result.createObjectStore('drafts')
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
    request.onblocked = () => reject(new Error('Draft storage blocked'))
  })
  try {
    return await new Promise<T>((resolve, reject) => {
      const tx = db.transaction('drafts', operation === 'get' ? 'readonly' : 'readwrite')
      const store = tx.objectStore('drafts')
      const req = operation === 'get' ? store.get(key) : operation === 'put' ? store.put(draft, key) : store.delete(key)
      tx.oncomplete = () => resolve(req.result as T)
      tx.onerror = () => reject(tx.error)
      tx.onabort = () => reject(tx.error)
    })
  } finally { db.close() }
}

export const saveStoryDraft = (key: string, draft: StoryDraft) => transact<void>(key, 'put', draft)
export const loadStoryDraft = (key: string) => transact<StoryDraft | undefined>(key, 'get')
export const deleteStoryDraft = (key: string) => transact<void>(key, 'delete')