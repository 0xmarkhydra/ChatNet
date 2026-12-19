import { useEffect, useRef, useState } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import { useTravelInvalidation } from './useTravelInvalidation'
import { TravelRequestError } from '../api/travelPassport'
import { forgetTravelCache, staleTravelCache, travelCacheFresh, useTravelCachedState, useTravelCacheKey, writeTravelCache } from './travelQueryCache'
import type { TravelPage } from '../api/travelResources'

export const travelOfflinePrefix=(username:string)=>'sovo:travel:offline:v1:'+encodeURIComponent(username)+':'
export function clearTravelOffline(username:string){
 try{const prefix=travelOfflinePrefix(username);for(let i=localStorage.length-1;i>=0;i--){const key=localStorage.key(i);if(key?.startsWith(prefix))localStorage.removeItem(key)}}catch{/* storage unavailable */}
}
export function useTravelResources<T extends { id: string }>(load: (signal: AbortSignal, after?: string) => Promise<TravelPage<T>>, offlineKey?:string, resource: 'journal' | 'resources' = 'resources', cache?: { username?: string; key: string }) {
  const loader = useLatest(load)
  const cacheKey = useTravelCacheKey(cache?.username, cache?.key)
  const [data, setData] = useTravelCachedState<TravelPage<T> | null>(cacheKey, cacheKey, null)
  const latestData = useLatest(data)
  const [error, setError] = useState(false)
  const [offline,setOffline]=useState(false)
  const [busy, setBusy] = useTravelCachedState(
    JSON.stringify([cacheKey, offlineKey]), null, !travelCacheFresh(cacheKey),
  )
  const [revision, setRevision] = useState(0)
  const controller = useRef<AbortController | null>(null)
  const loadedCount = useLatest(data?.items.length ?? 0)
  useEffect(() => {
    if (revision === 0 && travelCacheFresh(cacheKey) && latestData.current) return
    const abort = new AbortController()
    controller.current = abort
    const refreshPages = async () => {
      const target = loadedCount.current
      let page = await loader.current(abort.signal)
      const cursors = new Set<string>()
      while (!abort.signal.aborted && page.items.length < target && page.nextCursor && !cursors.has(page.nextCursor)) {
        const after = page.nextCursor
        cursors.add(after)
        const next = await loader.current(abort.signal, after)
        const items = [...new Map([...page.items, ...next.items].map(v => [v.id, v])).values()]
        page = { items, nextCursor: items.length === page.items.length || next.nextCursor === after ? null : next.nextCursor }
      }
      return page
    }
    void refreshPages().then(page => {
      if (!abort.signal.aborted) { setData(page); writeTravelCache(cacheKey, page); setError(false);setOffline(false)
        if(offlineKey)try{localStorage.setItem(offlineKey,JSON.stringify({items:page.items.slice(0,100),nextCursor:null}))}catch{/* offline copy unavailable */}
      }
    }).catch((err) => { if (!abort.signal.aborted) {const revoked=err instanceof TravelRequestError&&[401,403,404].includes(err.status);if(revoked||!cacheKey){setData(null);forgetTravelCache(cacheKey)}setOffline(false);setError(true)
      if(offlineKey&&navigator.onLine===false&&!(err instanceof TravelRequestError))try{const raw=localStorage.getItem(offlineKey);const copy=raw&&raw.length<=256000?JSON.parse(raw):null;if(Array.isArray(copy?.items)&&copy.items.every((v:unknown)=>v&&typeof v==='object'&&'id' in v&&typeof v.id==='string')){setData(copy);setOffline(true)}}catch{/* invalid local data */}
      if(offlineKey&&err instanceof TravelRequestError&&[401,403,404].includes(err.status))try{localStorage.removeItem(offlineKey)}catch{/* ignore */}
    }}).finally(() => {
      if (!abort.signal.aborted) { controller.current = null; setBusy(false) }
    })
    return () => { controller.current?.abort() }
  }, [loader, loadedCount, revision, offlineKey, cacheKey, latestData, setData, setBusy])
  function reload() { staleTravelCache(cacheKey); setError(false); setBusy(true); setRevision(n => n + 1) }
  useTravelInvalidation(true, (!data && !error) || busy, resource === 'journal' ? ['journal', 'private'] : ['resources', 'trips', 'posts'], reload)
  async function more() {
    if (!data?.nextCursor || controller.current) return
    const after = data.nextCursor
    const abort = new AbortController()
    controller.current = abort
    setBusy(true); setError(false)
    try {
      const page = await loader.current(abort.signal, after)
      if (!abort.signal.aborted) {
        const next = { items: [...new Map([...(latestData.current?.items ?? []), ...page.items].map(v => [v.id, v])).values()],
          nextCursor: page.nextCursor === after ? null : page.nextCursor }
        setData(next)
        writeTravelCache(cacheKey, next)
      }
    } catch (err) { if (!abort.signal.aborted) {setError(true);if(err instanceof TravelRequestError&&[401,403,404].includes(err.status)){setData(null);forgetTravelCache(cacheKey)}} }
    finally { if (!abort.signal.aborted) { controller.current = null; setBusy(false) } }
  }
  return { items: data?.items ?? [], loading: (!data && !error) || busy, error, offline, cursor: data?.nextCursor, reload, more }
}

export function useTravelMutation(onChanged: () => void) {
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
  const active = useRef<AbortController | null>(null)
  useEffect(() => () => active.current?.abort(), [])
  async function run(write: (signal: AbortSignal) => Promise<void>, onSuccess?: () => void) {
    if (active.current) return
    const abort = new AbortController()
    active.current = abort
    setBusy(true); setError(false)
    try {
      await write(abort.signal)
      if (!abort.signal.aborted) { onSuccess?.(); onChanged() }
    } catch { if (!abort.signal.aborted) setError(true) }
    finally { if (!abort.signal.aborted) { active.current = null; setBusy(false) } }
  }
  return { run, busy, error }
}
