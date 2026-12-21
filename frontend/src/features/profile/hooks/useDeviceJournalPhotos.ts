import { useContext, useEffect, useState } from 'react'
import { SessionContext } from '@/shared/context/SessionContext'
import type { MediaAttachment } from '@/shared/utils/media'
import { transact } from '../lib/travelDeviceStore'

type LocalPhoto = { id: string; file: File }
type LocalNote = { owner: number; id: string; photos: LocalPhoto[] }
const database = 'chatnet-journal-photos'

// Legacy servers accept text only. These files stay on this device and are never
// attached to a public note or uploaded after a server upgrade without consent.
export function useDeviceJournalPhotos(username: string, readOnly: boolean) {
  const session = useContext(SessionContext)?.session
  const owner =
    !readOnly && session?.user.username.toLowerCase() === username.toLowerCase() ? session.user.id : undefined
  const [revision, refresh] = useState(0)
  const [cache, setCache] = useState<{
    owner: number
    rows: Map<string, LocalNote>
    photos: Map<string, MediaAttachment[]>
  }>()
  useEffect(() => {
    if (!owner || typeof indexedDB === 'undefined') return
    let live = true
    const urls: string[] = []
    void transact<LocalNote[]>('readonly', (store) => store.index('owner').getAll(owner), database)
      .then((rows) => {
        if (!live) return
        const photos = new Map<string, MediaAttachment[]>()
        for (const row of rows)
          photos.set(
            row.id,
            row.photos.map(({ id, file }) => {
              const url = URL.createObjectURL(file)
              urls.push(url)
              return {
                storageRef: id,
                name: file.name,
                contentType: file.type,
                sizeBytes: file.size,
                kind: 'image',
                url,
              }
            }),
          )
        setCache({ owner, rows: new Map(rows.map((r) => [r.id, r])), photos })
      })
      .catch(() => {
        /* The server journal remains available without browser storage. */
      })
    return () => {
      live = false
      urls.forEach((url) => URL.revokeObjectURL(url))
    }
  }, [owner, revision])
  const current = cache && cache.owner === owner ? cache : undefined
  async function change(id: string, keep: string[], files: File[], commit: () => Promise<void>) {
    if (!owner || !current) throw Error('Device storage unavailable')
    const before = current.rows.get(id)
    const photos = [
      ...(before?.photos ?? []).filter((p) => keep.includes(p.id)),
      ...files.map((file) => ({ id: 'device:' + crypto.randomUUID(), file })),
    ]
    const put = (row?: LocalNote) =>
      row ? transact('readwrite', (store) => store.put(row), database)
          : transact('readwrite', (store) => store.delete([owner, id]), database)
    await put(photos.length ? { owner, id, photos } : undefined)
    try {
      await commit()
    } catch (error) {
      await put(before)
      throw error
    }
    refresh((v) => v + 1)
  }
  return { photos: current?.photos, change }
}
