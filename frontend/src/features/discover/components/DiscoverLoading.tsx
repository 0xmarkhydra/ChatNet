import { useUiTranslation } from '@/shared/i18n/locale'
import { Skeleton } from '@/shared/ui/skeleton'

const layouts = {
  destinations: 'grid-cols-1 md:grid-cols-[1.5fr_1fr_1fr]',
  places: 'grid-cols-[repeat(auto-fill,minmax(min(100%,15rem),1fr))]',
  photos: 'grid-cols-2 sm:grid-cols-3 lg:grid-cols-4',
  posts: 'grid-cols-2 md:grid-cols-3 xl:grid-cols-4',
  topics: 'grid-cols-[repeat(auto-fill,minmax(min(100%,15rem),1fr))]',
  people: 'grid-cols-[repeat(auto-fill,minmax(min(100%,17rem),1fr))]',
  list: 'grid-cols-1',
  map: 'grid-cols-1',
} as const

type Props = { layout:keyof typeof layouts; label?:string; count?:number }

export default function DiscoverLoading({layout,label,count}:Props) {
  const t=useUiTranslation()
  const blocks=count ?? (layout==='map'?1:layout==='posts'||layout==='photos'?4:3)
  return <div role="status" className={'grid min-w-0 gap-3 '+layouts[layout]}>
    <span className="sr-only">{label ?? t('common.loadingDots')}</span>
    {Array.from({length:blocks},(_,i)=>{
      if(layout==='map') return <Skeleton key={i} className="h-64 rounded-ui-lg bg-secondary"/>
      if(layout==='destinations') return <Skeleton key={i} className={'h-52 rounded-ui-lg bg-border lg:h-64 '+(i?'hidden md:block':'')}/>
      if(layout==='photos') return <Skeleton key={i} className="aspect-square rounded-ui-lg bg-border"/>
      return <div aria-hidden="true" key={i} className="min-w-0 overflow-hidden rounded-ui-lg border border-border bg-card">
        {(layout==='places'||layout==='posts') && <Skeleton className={layout==='places'?'aspect-video':'aspect-[4/5]'}/>}
        <div className="flex items-center gap-3 p-4">
          {(layout==='people'||layout==='topics') && <Skeleton className="size-11 shrink-0 rounded-full"/>}
          <div className="grid grow gap-2"><Skeleton className="h-4 w-2/3"/><Skeleton className="h-3 w-1/2"/></div>
        </div>
      </div>
    })}
  </div>
}
