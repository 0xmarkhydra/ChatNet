import { useEffect, useState } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import type { ProfileRequest } from '../api/profile'
import { readCollectionPost, readTravelPlaces, readTravelSavedPosts, type TravelReference } from '../api/travelResources'
import { parsePostExtras, parseMapCheckIn } from '../../feed'
import { useTravelResources } from './useTravelResources'
export type Choice = TravelReference & {
  id: string
  title: string
  subtitle: string
  saved: boolean
  photo?: string
}
export const refKey = (item: TravelReference) =>
  item.placeId ? 'place:' + item.placeId : 'post:' + item.postId
export const normalize = (text: string) =>
  text
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replaceAll('đ', 'd')
    .trim()
function firstPhoto(post: object) {
  if (!('attachments' in post) || !Array.isArray(post.attachments)) return
  for (const file of post.attachments)
    if (file?.kind === 'image' && typeof file.url === 'string' && /^(https?:\/\/|\/[^/])/.test(file.url))
      return file.url as string
}
function postChoice(post: { id: number; content: string }, saved: boolean): Choice {
  const { caption, location } = parsePostExtras(post.content)
  const ref = { placeId: null, postId: post.id }
  const author = 'authorDisplayName' in post && typeof post.authorDisplayName === 'string' && post.authorDisplayName.trim() ? post.authorDisplayName
    : 'author' in post && typeof post.author === 'string' ? '@' + post.author : ''
  const place = parseMapCheckIn(location)?.name || location
  const title = caption.trim().slice(0, 140)
  return { ...ref, id: refKey(ref), title: title || author || place,
    subtitle: [title && author, (title || author) && place].filter(Boolean).join(' · '), saved, photo: firstPhoto(post) }
}

// Collection references need not be in the normal Saved list. Resolve only
// missing post previews through the authenticated post endpoint, never cache them on disk.
export function useCollectionPreviews(request: ProfileRequest, refs: readonly TravelReference[], catalog: Map<string, Choice>, enabled = true) {
  const api = useLatest(request)
  const key = enabled ? [...new Set(refs.flatMap(item => item.postId != null && !catalog.has(refKey(item)) ? [item.postId] : []))].sort((a, b) => a - b).join(',') : ''
  const [loaded, setLoaded] = useState<{ key: string; choices: Choice[] }>({ key: '', choices: [] })
  useEffect(() => {
    if (!key) return
    const abort = new AbortController()
    const ids = key.split(',').map(Number)
    const result: Choice[] = []
    let index = 0
    async function worker() {
      while (!abort.signal.aborted && index < ids.length) {
        const id = ids[index++]
        try {
          const post = await readCollectionPost(api.current, id, abort.signal)
          if (!abort.signal.aborted) result.push(postChoice(post, false))
        } catch { /* unavailable posts keep the reference fallback */ }
      }
    }
    void Promise.all(Array.from({ length: Math.min(4, ids.length) }, worker)).then(() => {
      if (!abort.signal.aborted) setLoaded({ key, choices: result })
    })
    return () => abort.abort()
  }, [api, key])
  return new Map([...(loaded.key === key ? loaded.choices.map(choice => [choice.id, choice] as const) : []), ...catalog])
}

export type ChoiceKind = 'place' | 'post'

export async function readChoices(request: ProfileRequest, kind: ChoiceKind, query: string, signal: AbortSignal, before?: string, savedOnly = false) {
  if (kind === 'post') {
    const page = await readTravelSavedPosts(request, query, signal, before)
    return { ...page, items: page.items.map(post => postChoice(post, true)) }
  }
  const places = await readTravelPlaces(request, query, signal, savedOnly)
  const items = places.map((p): Choice => {
    const ref = { placeId: p.id, postId: null }
    return { ...ref, id: refKey(ref), title: p.name,
      subtitle: p.province === p.name ? '' : p.province || '', saved: !!p.saved }
  })
  return { items, nextCursor: null }
}

export function useChoiceSearch(search: string) {
  const term = search.trim()
  const [query, setQuery] = useState('')
  useEffect(() => {
    if (query === term) return
    const timer = window.setTimeout(() => setQuery(term), 300)
    return () => window.clearTimeout(timer)
  }, [term, query])
  return { query, waiting: term !== query }
}

type Source = ReturnType<typeof useTravelResources<Choice>>
export type ChoiceSources = { posts: Source; places: Source }

// Mount a separate pair of sources for each settled search. A failed source
// never discards the other list or its pagination cursor.
export function useCollectionChoices(
  request: ProfileRequest,
  { query = '', savedOnly = false, skipPlaces = false, skipPosts = false } = {},
): ChoiceSources {
  const places = useTravelResources<Choice>(async signal =>
    skipPlaces ? { items: [], nextCursor: null } : readChoices(request, 'place', query, signal, undefined, savedOnly))
  const posts = useTravelResources<Choice>(async (signal, before) =>
    skipPosts ? { items: [], nextCursor: null } : readChoices(request, 'post', query, signal, before))
  return { places, posts }
}
