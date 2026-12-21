import { useRef } from 'react'
import { ArrowLeft, ArrowRight, ExternalLink, MapPin } from 'lucide-react'
import { Link, useNavigate } from 'react-router-dom'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import { placeUrl } from '@/shared/api/places'
import MediaAttachmentsView from '@/shared/ui/MediaAttachmentsView'
import { parsePostExtras, PostExtrasView } from '../../feed'
import type { PublicPost } from '../api/socialDiscovery'

type Props={posts:PublicPost[]; id:number|null; select:(id:number|null)=>void}
export default function DiscoverPostDialog({posts,id,select}:Props) {
  const t=useUiTranslation()
  const locale=useUiLocale()
  const navigate=useNavigate()
  const opener=useRef<HTMLElement | null>(null)
  const index=posts.findIndex(item=>item.id===id)
  const post=posts[index]
  if (!post) return null
  const extras=parsePostExtras(post.content)
  const profile=(name:string)=>'/users/'+encodeURIComponent(name)
  return <Dialog open onOpenChange={open=>{if(!open)select(null)}}>
    <DialogContent aria-describedby={undefined}
      onOpenAutoFocus={()=>{opener.current=document.activeElement instanceof HTMLElement?document.activeElement:null}}
      onCloseAutoFocus={event=>{
        if (opener.current?.isConnected) {
          event.preventDefault()
          opener.current.focus({preventScroll:true})
        }
      }} className="max-w-3xl grid-cols-[minmax(0,1fr)] gap-3 p-4 sm:p-6">
      <DialogTitle className="pr-9 wrap-anywhere">
        <Link to={profile(post.author)} className="text-foreground no-underline hover:underline">{post.authorDisplayName || post.author}</Link>
      </DialogTitle>
      <div key={post.id} className="grid max-h-[60dvh] min-w-0 gap-3 overflow-y-auto wrap-anywhere">
        {post.createdAt && <time className="text-ui-caption text-muted-foreground" dateTime={post.createdAt}>{formatUiDate(post.createdAt,locale,{dateStyle:'medium',timeStyle:'short'})}</time>}
        <PostExtrasView extras={extras} onAuthorOpen={name=>navigate(profile(name))}/>
        {extras.caption && <p className="whitespace-pre-wrap">{extras.caption}</p>}
        {!!post.attachments?.length && <MediaAttachmentsView items={post.attachments}/>}
        {post.place && <Link className="flex items-center gap-1 text-primary" to={placeUrl(post.place.id)}><MapPin size={16}/>{post.place.name}</Link>}
        {!!post.topics?.length && <div className="flex flex-wrap gap-2">{post.topics.map(name=><Link key={name} className="text-primary" to={'/discover?tab=topics&topic='+encodeURIComponent(name)}>#{name}</Link>)}</div>}
      </div>
      <div className="flex flex-wrap items-center justify-between gap-2 border-t border-border pt-3">
        {posts.length > 1 && <Button variant="outline" size="icon" className="size-control-touch" aria-label={t('discover.prevPost')} disabled={index===0} onClick={()=>select(posts[index-1].id)}><ArrowLeft size={17}/></Button>}
        <Button asChild className="h-auto min-h-control-touch min-w-0 flex-1 whitespace-normal px-2 text-center text-ui-label text-primary-foreground! no-underline!"><Link to={feedPostPath(post.id,post.author)}>{t('discover.viewPost')}<ExternalLink size={16}/></Link></Button>
        {posts.length > 1 && <Button variant="outline" size="icon" className="size-control-touch" aria-label={t('discover.nextPost')} disabled={index===posts.length-1} onClick={()=>select(posts[index+1].id)}><ArrowRight size={17}/></Button>}
      </div>
    </DialogContent>
  </Dialog>
}
