import DiscoverLoading from './DiscoverLoading'
import { lazy, Suspense, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { Film, ImageOff } from 'lucide-react'
import { useLatest } from '@/shared/hooks/useLatest'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { Button } from '@/shared/ui/button'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import { readPlaceMedia, type PlaceMedia } from '../api/placeMedia'

const MediaViewer = lazy(() => import('@/shared/ui/MediaViewer'))

function Thumbnail({ item }: { item:PlaceMedia }) {
  const [failed,setFailed] = useState(false)
  if (failed) return <ImageOff aria-hidden="true" />
  if (item.kind === 'video') return <><video muted playsInline preload="metadata" className="size-full object-cover" src={item.url} onError={() => setFailed(true)} />
    <Film className="absolute right-2 bottom-2 rounded-ui-md bg-card p-1 text-primary" size={28}/></>
  return <img className="size-full object-cover" loading="lazy" referrerPolicy="no-referrer" alt="" src={item.url} onError={() => setFailed(true)} />
}

export default function PlaceGallery({request,placeId}: {request:ApiRequest; placeId:string}) {
  const t = useUiTranslation()
  const api = useLatest(request)
  const [items,setItems] = useState<PlaceMedia[]>([])
  const [active,setActive] = useState(-1)
  const [page,setPage] = useState({before:0,attempt:0})
  const [next,setNext] = useState<number|null>(null)
  const [status,setStatus] = useState<'loading'|'ready'|'error'>('loading')
  useEffect(() => {
    const controller = new AbortController()
    void readPlaceMedia(api.current,placeId,page.before,controller.signal).then(result => {
      if (controller.signal.aborted) return
      setItems(old => [...new Map([...old,...result.media].map(item => [item.id,item])).values()])
      setNext(result.next)
      setStatus('ready')
    }).catch(() => {if (!controller.signal.aborted) setStatus('error')})
    return () => controller.abort()
  }, [api,placeId,page])
  return <section className="grid min-w-0 gap-3" aria-label={t('discover.gallery')}>
    <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
      {items.map((item,index) => <div key={item.id} className="grid min-w-0 gap-1">
        <button type="button" aria-label={t('discover.gallery') + ' · @' + item.author + ' · ' + (index+1)}
          className="relative grid aspect-square w-full place-items-center overflow-hidden rounded-ui-lg border-0 bg-muted p-0" onClick={() => setActive(index)}>
          <Thumbnail item={item}/>
        </button>
        <Link className="truncate text-ui-caption text-primary" to={feedPostPath(item.postId,item.author)}>@{item.author} · {t('discover.viewPost')}</Link>
      </div>)}
    </div>
    {status === 'loading' ? <DiscoverLoading layout="photos"/>
      : status === 'error' ? <Button variant="outline" onClick={() => { setStatus('loading'); setPage({...page,attempt:page.attempt+1}) }}>{t('discover.placeFailure')} · {t('common.retry')}</Button>
      : next ? <Button variant="outline" onClick={() => { setStatus('loading'); setPage({before:next,attempt:0}) }}>{t('discover.moreMedia')}</Button>
      : !items.length && <p>{t('discover.noMedia')}</p>}
    {active >= 0 && <Suspense fallback={<p role="status">{t('common.loadingDots')}</p>}>
      <MediaViewer items={items} activeIndex={active} onChange={setActive} onClose={() => setActive(-1)} variant="fullscreen" modal />
    </Suspense>}
  </section>
}
