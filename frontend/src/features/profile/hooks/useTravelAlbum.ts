import { transact } from '../lib/travelDeviceStore'
import { useContext, useEffect, useState, useRef } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import { SessionContext } from '@/shared/context/SessionContext'

import { readAlbum, removeAlbumItem, saveAlbum } from '../api/travelResources'
import { useTravelResources } from './useTravelResources'
import type { ProfileRequest } from '../api/profile'
import type { MediaAttachment } from '@/shared/utils/media'

type StoredMemory = { id: string; owner: number; place: string; createdAt: string; file: File }
export type AlbumMemory = {
  key: string
  label: string
  createdAt: string
  post: null
  item: {
    kind: 'image' | 'video'
    storageRef: string
    name: string
    url: string
    contentType: string
    sizeBytes: number
  }
}

// Older versions stored files only in this browser. Sync them only on explicit request.
export function useTravelAlbum(request: ProfileRequest, username: string, sessionKey: string) {
  const context = useContext(SessionContext)
  const session = context?.session
  const owner =
    session?.sessionId === sessionKey && session.user.username.toLowerCase() === username.toLowerCase()
      ? session.user.id
      : undefined
  const server = useTravelResources((signal, after) =>
    owner ? readAlbum(request, signal, after) : Promise.resolve({ items: [], nextCursor: null }),
    undefined, 'resources', owner ? { username, key: 'album' } : undefined,
  )
  const refreshAlbum = useLatest(server.reload)
  const uploads = useRef(new WeakMap<File, MediaAttachment>())
  const active = useRef(new Set<AbortController>())
  useEffect(() => {
    const pending = active.current
    const refresh = window.setInterval(
      () => {
        if (owner && document.visibilityState === 'visible') refreshAlbum.current()
      },
      50 * 60 * 1000,
    )
    return () => {
      window.clearInterval(refresh)
      pending.forEach((c) => c.abort())
    }
  }, [owner, refreshAlbum])
  const [revision, setRevision] = useState(0)
  const [album, setAlbum] = useState<{ owner: number; items: AlbumMemory[]; error: boolean }>()
  const reloadDevice = () => setRevision((v) => v + 1)
  useEffect(() => {
    if (!owner) return
    let live = true
    const urls: string[] = []
    void transact<StoredMemory[]>('readonly', (store) => store.index('owner').getAll(owner))
      .then((rows) => {
        if (!live) return
        const items = rows
          .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
          .map<AlbumMemory>((row) => {
            const url = URL.createObjectURL(row.file)
            urls.push(url)
            return {
              key: 'device:' + row.id,
              label: row.place,
              createdAt: row.createdAt,
              post: null,
              item: {
                storageRef: row.id,
                kind: row.file.type.startsWith('video/') ? 'video' : 'image',
                name: row.file.name,
                contentType: row.file.type,
                sizeBytes: row.file.size,
                url,
              },
            }
          })
        setAlbum({ owner, items, error: false })
      })
      .catch(() => {
        if (live) setAlbum({ owner, items: [], error: true })
      })
    return () => {
      live = false
      urls.forEach((url) => URL.revokeObjectURL(url))
    }
  }, [owner, revision])

  const current = () =>
    owner &&
    context?.sessionRef.current?.sessionId === sessionKey &&
    context.sessionRef.current.user.id === owner
  async function write(action: (signal: AbortSignal) => Promise<void>) {
    if (!current()) throw Error('Session changed')
    const controller = new AbortController()
    active.current.add(controller)
    try {
      await action(AbortSignal.any([controller.signal, AbortSignal.timeout(10 * 60 * 1000)]))
      if (current()) server.reload()
    } finally {
      active.current.delete(controller)
    }
  }
  async function save(files: File[], place: string) {
    if (server.error || server.loading) throw Error('Album unavailable')
    await write((signal) => saveAlbum(request, files, place, uploads.current, signal))
  }
  // Keep an explicit device-only option while the API is unavailable. Never
  // silently redirect a failed server save into this database.
  async function saveDevice(files: File[], place: string) {
    if (!owner || !current() || !files.length || files.length > 12 || !place.trim())
      throw Error('Invalid device album')
    const createdAt = new Date().toISOString()
    await transact(
      'readwrite',
      (store) =>
        files.map((file) =>
          store.add({
            id: crypto.randomUUID(),
            owner,
            createdAt,
            file,
            place: place.trim(),
          } satisfies StoredMemory),
        )[0],
    )
    reloadDevice()
  }
  async function remove(key: string) {
    if (!owner || !current()) throw Error('Session changed')
    if (!key.startsWith('device:')) return write((signal) => removeAlbumItem(request, key, signal))
    await transact('readwrite', (store) => store.delete([owner, key.slice(7)]))
    reloadDevice()
  }
  async function syncDevice(key: string) {
    if (!owner || !current() || !key.startsWith('device:')) throw Error('Invalid device item')
    const row = await transact<StoredMemory>('readonly', (store) => store.get([owner, key.slice(7)]))
    if (!row || row.owner !== owner) throw Error('Missing device item')
    await save([row.file], row.place)
    await remove(key)
  }
  const remote = server.items.map<AlbumMemory>((row) => ({
    key: row.id,
    label: row.place,
    createdAt: row.createdAt,
    post: null,
    item: row.media,
  }))
  return {
    enabled: !!owner,
    unavailable: server.error,
    items: owner ? [...remote, ...(album?.owner === owner ? album.items : [])] : [],
    error: server.error || (album?.owner === owner && !!album?.error),
    save,
    saveDevice,
    remove,
    syncDevice,
    loading: server.loading,
    more: server.cursor ? server.more : undefined,
    reload() {
      server.reload()
      reloadDevice()
    },
  }
}
