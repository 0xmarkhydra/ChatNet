// Personal user-created stickers only. Provider assets must never be copied here.
export type PersonalSticker = { id: string; image: Blob; createdAt: number }
const DB = 'chatnet-personal-stickers'
const STORE = 'users'
const LIMIT = 30

function open(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB, 1)
    request.onupgradeneeded = () => request.result.createObjectStore(STORE)
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
    request.onblocked = () => reject(new Error('Sticker storage unavailable'))
  })
}

export async function listPersonalStickers(userId: number): Promise<PersonalSticker[]> {
  const db = await open()
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction(STORE, 'readonly')
      const request = tx.objectStore(STORE).get(String(userId))
      request.onsuccess = () => resolve(Array.isArray(request.result) ? request.result : [])
      request.onerror = () => reject(request.error)
      tx.onabort = () => reject(tx.error)
    })
  } finally { db.close() }
}

async function mutate(userId: number, update: (items: PersonalSticker[]) => PersonalSticker[]): Promise<void> {
  const db = await open()
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE, 'readwrite')
      const store = tx.objectStore(STORE)
      const key = String(userId)
      const request = store.get(key)
      request.onsuccess = () => {
        try { store.put(update(Array.isArray(request.result) ? request.result : []), key) }
        catch { tx.abort() }
      }
      tx.oncomplete = () => resolve()
      tx.onerror = () => reject(tx.error)
      tx.onabort = () => reject(tx.error || new Error('Sticker storage unavailable'))
    })
  } finally { db.close() }
}

export async function savePersonalSticker(userId: number, image: Blob): Promise<void> {
  if (image.type !== 'image/png' || image.size < 1 || image.size > 4 * 1024 * 1024) throw new Error('Invalid sticker')
  const item = { id: crypto.randomUUID(), image, createdAt: Date.now() }
  await mutate(userId, items => {
    if (items.length >= LIMIT) throw new Error('Sticker library full')
    return [item, ...items]
  })
}

export async function removePersonalSticker(userId: number, id: string): Promise<void> {
  await mutate(userId, items => items.filter(item => item.id !== id))
}
