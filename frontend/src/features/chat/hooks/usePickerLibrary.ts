import { useState } from 'react'
import { isGifId, readLibrary, type Library } from '../utils/stickerPacks'

export function usePickerLibrary(userId: number | undefined, kind: 'stickers' | 'gifs') {
  const legacyKey = 'soco.stickers.' + (userId ?? 'guest')
  const key = legacyKey + '.' + kind
  const [library, setLibrary] = useState<Library>(() => {
    // Leave the legacy store intact so each shelf can import its own IDs independently.
    let source = legacyKey
    try { if (localStorage.getItem(key) !== null) source = key } catch { /* In-memory only. */ }
    const { recent, favorites } = readLibrary(source)
    const belongs = (id: string) => isGifId(id) === (kind === 'gifs')
    return { recent: recent.filter(belongs), favorites: favorites.filter(belongs) }
  })

  function save(next: Library) {
    setLibrary(next)
    try { localStorage.setItem(key, JSON.stringify(next)) } catch { /* In-memory only. */ }
  }

  function toggle(id: string) {
    const rest = library.favorites.filter(value => value !== id)
    save({ ...library, favorites: rest.length === library.favorites.length ? [id, ...rest].slice(0, 100) : rest })
  }

  function remember(id: string) {
    save({ ...library, recent: [id, ...library.recent.filter(value => value !== id)].slice(0, 30) })
  }

  return { library, hearts: { favorites: library.favorites, toggle }, remember }
}
