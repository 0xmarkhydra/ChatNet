export function transact<T>(
  mode: IDBTransactionMode,
  action: (store: IDBObjectStore) => IDBRequest<T>,
  database = 'chatnet-travel-album',
) {
  return new Promise<T>((resolve, reject) => {
    const open = indexedDB.open(database, 1)
    open.onupgradeneeded = () => {
      open.result.createObjectStore('memories', { keyPath: ['owner', 'id'] }).createIndex('owner', 'owner')
    }
    open.onerror = () => reject(open.error)
    open.onsuccess = () => {
      const db = open.result
      try {
        const tx = db.transaction('memories', mode)
        tx.onabort = () => reject(tx.error)
        try {
          const request = action(tx.objectStore('memories'))
          tx.oncomplete = () => resolve(request.result)
        } catch (error) {
          tx.abort()
          reject(error)
        }
      } catch (error) {
        reject(error)
      } finally {
        db.close()
      }
    }
  })
}
