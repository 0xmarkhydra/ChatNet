import DiscoverLoading from './DiscoverLoading'
import { useState } from 'react'
import { ExternalLink, FileText, Film, Images, MapPin } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import type { ApiRequest } from '@/shared/types/api'
import { parsePostExtras } from '../../feed'
import { readGlobalPosts, type PublicPost } from '../api/socialDiscovery'
import { useSocialPage } from '../hooks/useSocialPage'
import DiscoverPostDialog from './DiscoverPostDialog'

function PostTile({post,grid,open}:{post:PublicPost; grid:boolean;open:()=>void}){
  const t=useUiTranslation()
  const [failed,setFailed]=useState(false)
  const {caption,location}=parsePostExtras(post.content)
  const media=post.attachments?.filter(a=>a.url && (a.kind==='image'||a.kind==='video'))
  const cover=media?.[0]
  const label=caption || post.place?.name || location || t('discover.viewPost')
  return <article className="flex min-w-0 flex-col overflow-hidden rounded-ui-lg border border-border bg-card shadow-ui-sm hover:border-primary/50">
    <button type="button" onClick={open} className="group flex min-w-0 flex-1 flex-col border-0 bg-card p-0 text-left text-foreground focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring" aria-label={t('discover.previewPost')+' · '+post.author+' · '+label.slice(0,90)}>
      {cover && !failed ? <span className={'relative block w-full overflow-hidden bg-muted '+(grid?'aspect-[4/5]':'aspect-video')}>
        {cover.kind==='image' ? <img loading="lazy" decoding="async" alt="" referrerPolicy="no-referrer" className="size-full object-cover motion-safe:transition-transform motion-safe:group-hover:scale-105" src={cover.url} onError={()=>setFailed(true)}/>
          : <video muted playsInline preload="metadata" className="size-full object-cover" src={cover.url} onError={()=>setFailed(true)}/>}
        {(cover.kind==='video'||(media?.length??0)>1) && <span className="absolute top-2 right-2 rounded-ui-md bg-card p-1.5 text-primary">{cover.kind==='video'?<Film size={17}/>:<Images size={17}/>}</span>}
      </span> : <span className={'flex w-full flex-col justify-center gap-3 bg-linear-to-br from-secondary via-accent to-primary/10 p-3 sm:p-5 '+(grid?'aspect-[4/5]':'min-h-32')}>
        <FileText size={21} className="text-primary"/><strong className="line-clamp-4 wrap-anywhere text-ui-body">{label}</strong>
      </span>}
      <span className="grid w-full min-w-0 gap-1 px-3 pt-3">
        {cover && !failed && <span className="line-clamp-2 wrap-anywhere text-ui-label font-medium">{label}</span>}
        {(post.place?.name || location) && <span className="flex min-w-0 items-center gap-1 text-ui-caption text-primary"><MapPin size={14} className="shrink-0"/><span className="truncate">{post.place?.name || location}</span></span>}
      </span>
    </button>
    <Link className="flex min-h-control-touch items-center justify-between gap-1 px-3 text-ui-caption text-muted-foreground no-underline hover:text-primary"
      aria-label={t('discover.viewPost')+' · @'+post.author} title={t('discover.viewPost')} to={feedPostPath(post.id,post.author)}>
      <span className="truncate">@{post.author}</span><ExternalLink size={15} className="shrink-0"/>
    </Link>
  </article>
}

export default function GlobalPosts({request,query,grid,preview=false}:{preview?:boolean;request:ApiRequest;query:string;grid:boolean}){
  const t=useUiTranslation()
  const page=useSocialPage(request,query,readGlobalPosts)
  const [active,setActive]=useState<number|null>(null)
  if (preview && !page.items.length && page.status !== 'loading') return null
  const visible = preview ? page.items.slice(0,3) : page.items
  return <>
    <div className={'grid min-w-0 gap-3 '+(grid?'grid-cols-2 md:grid-cols-3 xl:grid-cols-4':'grid-cols-1')}>
      {visible.map(post=><PostTile key={post.id} post={post} grid={grid} open={()=>setActive(post.id)}/>)}
    </div>
    {page.status==='loading'?<DiscoverLoading layout={grid?'posts':'list'} count={page.items.length ? 1 : undefined}/>
      :preview?null:page.status==='error'?<div role="alert">{t('discover.postsFailed')} <Button variant="outline" onClick={page.load}>{t('common.retry')}</Button></div>
      :page.next?<Button variant="outline" className="min-h-control-touch" onClick={page.load}>{t('discover.loadPosts')}</Button>
      :!page.items.length && <p role="status">{t('discover.noMatch')}</p>}
    <DiscoverPostDialog posts={visible} id={active} select={setActive}/>
  </>
}
