import { useEffect, useState } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import type { ProfileRequest } from '../api/profile'
import { readCollectionPost, readTravelChoices, type TravelReference } from '../api/travelResources'
import { parsePostExtras, parseMapCheckIn } from '../../feed'
import { useTravelResources } from './useTravelResources'
import bike from '@/shared/assets/travel/bike.webp'
import lake from '@/shared/assets/travel/p0.webp'
import bay from '@/shared/assets/travel/p1.webp'
import bridge from '@/shared/assets/travel/p3.webp'
import pine from '@/shared/assets/travel/p4.webp'
import sea from '@/shared/assets/travel/p5.webp'
import street from '@/shared/assets/travel/street.webp'
import sun from '@/shared/assets/travel/sun.webp'
import yellow from '@/shared/assets/travel/yellow.webp'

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
export function coverFor(item: TravelReference, title: string) {
  const name = normalize(title)
  if (name.includes('ha noi')) return lake
  if (/ha long|quang ninh/.test(name)) return bay
  if (name.includes('da nang')) return bridge
  if (/da lat|lam dong/.test(name)) return pine
  if (/phu quoc|bien|nha trang/.test(name)) return sea
  if (name.includes('hoi an')) return street
  const pictures = [bike, sun, yellow, bridge, sea, pine, bay, street, lake]
  const hash = Array.from(refKey(item)).reduce((total, c) => (total * 31 + c.charCodeAt(0)) >>> 0, 0)
  return pictures[hash % pictures.length]
}
function firstPhoto(post: object) {
  if (!('attachments' in post) || !Array.isArray(post.attachments)) return
  for (const file of post.attachments)
    if (file?.kind === 'image' && typeof file.url === 'string' && /^(https?:\/\/|\/[^/])/.test(file.url))
      return file.url as string
}
function postChoice(post: { id: number; content: string }, saved: boolean): Choice {
  const { caption, location } = parsePostExtras(post.content)
  const ref = { placeId: null, postId: post.id }
  return { ...ref, id: refKey(ref), title: caption.trim().slice(0, 140),
    subtitle: parseMapCheckIn(location)?.name || location, saved, photo: firstPhoto(post) }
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

export function useCollectionChoices(request: ProfileRequest, readOnly: boolean) {
  return useTravelResources<Choice>(async (signal) => {
    if (readOnly) return { items: [], nextCursor: null }
    const { places, posts } = await readTravelChoices(request, signal)
    const saved = posts.map(p => postChoice(p, true))
    const locations = places.map((p) => {
      const ref = { placeId: p.id, postId: null }
      return {
        ...ref,
        id: refKey(ref),
        title: p.name,
        subtitle: p.province === p.name ? '' : p.province || '',
        saved: !!p.saved,
      }
    })
    return {
      items: [...locations.filter((p) => p.saved), ...saved, ...locations.filter((p) => !p.saved)],
      nextCursor: null,
    }
  })
}
