import type { StoryDraft } from '../types'

async function transact<T>(mode: IDBTransactionMode, run: (store: IDBObjectStore) => IDBRequest<T>): Promise<T> {
  const db = await new Promise<IDBDatabase>((resolve, reject) => {
    const request = indexedDB.open('chatnet-story-drafts', 1)
    request.onupgradeneeded = () => request.result.createObjectStore('drafts')
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
    request.onblocked = () => reject(new Error('Draft storage blocked'))
  })
  try {
    return await new Promise<T>((resolve, reject) => {
      const tx = db.transaction('drafts', mode)
      const store = tx.objectStore('drafts')
      const req = run(store)
      tx.oncomplete = () => resolve(req.result as T)
      tx.onerror = () => reject(tx.error)
      tx.onabort = () => reject(tx.error)
    })
  } finally { db.close() }
}

export function saveStoryDraft(owner: string, draft: StoryDraft) {
  const storageKey = owner + ':' + crypto.randomUUID()
  const saved = { ...draft, storageKey, draftUpdatedAt: new Date().toISOString() }
  return transact('readwrite', store => {
    if (draft.storageKey) store.delete(draft.storageKey)
    return store.put(saved, storageKey)
  }).then(() => saved)
}

export const markStorySubmitted = (draft: StoryDraft & { storageKey: string }, unconfirmed: boolean) =>
  transact('readwrite', store => store.put({ ...draft, unconfirmed }, draft.storageKey))

export const deleteStoryDraft = (key: string) => transact('readwrite', store => store.delete(key))

export async function listStoryDraftKeys(owner: string) {
  const keys = await transact('readonly', store => store.getAllKeys(IDBKeyRange.bound(owner, owner + ':\uffff')))
  return keys.filter((key): key is string => typeof key === 'string' && (key === owner || key.startsWith(owner + ':')))
}

export async function loadStoryDraft(key: string): Promise<StoryDraft | undefined> {
  const draft = await transact('readonly', store => store.get(key))
  return draft && { ...draft, storageKey: key }
}
