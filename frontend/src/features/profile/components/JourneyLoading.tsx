import { ChevronLeft, ChevronRight, Globe2, MapPin } from 'lucide-react'
import { Skeleton as BaseSkeleton } from '@/shared/ui/skeleton'
import { cn } from '@/shared/lib/utils'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { TravelPassport } from '../api/travelPassport'

const mix = 'bg-[color-mix(in_srgb,var(--soco-blue)_8%,var(--soco-canvas))]'
const sheen = "before:pointer-events-none before:absolute before:inset-0 before:bg-[linear-gradient(110deg,transparent_20%,color-mix(in_srgb,var(--soco-canvas)_65%,transparent)_50%,transparent_80%)] before:content-[''] before:[transform:translateX(-100%)] before:animate-journey-shimmer motion-reduce:before:hidden motion-reduce:before:animate-none"
const shimmer = cn('relative overflow-hidden', mix, sheen)
const heroShimmer = cn(
  'overflow-hidden bg-[linear-gradient(125deg,color-mix(in_srgb,var(--soco-blue)_18%,var(--soco-canvas)),color-mix(in_srgb,var(--soco-blue)_8%,var(--soco-canvas))_55%,color-mix(in_srgb,var(--soco-blue)_16%,var(--soco-canvas)))]',
  sheen, 'before:-z-1 before:opacity-55',
  '[&_[data-shimmer]]:bg-[color-mix(in_srgb,var(--soco-canvas)_85%,transparent)]',
)

function Skeleton({ className, ...props }: React.ComponentProps<typeof BaseSkeleton>) {
  return <BaseSkeleton {...props} data-shimmer className={cn(shimmer, 'animate-none rounded-md', className)} />
}

const card = 'min-w-0 overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-card'
const split = 'grid min-w-0 gap-4 @min-[760px]:grid-cols-[minmax(0,1.92fr)_minmax(272px,1fr)]'

export function JourneyProgress({ data, loading = false }: { data: TravelPassport | null; loading?: boolean }) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const total = data?.provincesTotal
  const visited = data?.provincesVisited
  const known = total != null && total > 0 && visited != null
  const value = known ? Math.min(total, Math.max(0, visited)) : 0
  const number = (n: number | null | undefined) => n == null ? '—' : formatUiNumber(n, locale)
  return <div className="mt-3 grid gap-3 border-0 border-t border-solid border-border-subtle px-2 pt-4">
    <div className="grid gap-2.5">
      <div className="flex items-center gap-2">
        <span className="grid size-8 shrink-0 place-items-center rounded-ui-md bg-primary/10 text-primary"><MapPin size={16} aria-hidden="true"/></span>
        <span className="min-w-0 flex-1 text-ui-caption font-medium text-muted-foreground">{t('profile.visitedProvinces')}</span>
        {loading ? <Skeleton className="h-4 w-10"/> : <strong className="shrink-0 text-ui-label tabular-nums">{number(visited)} <span className="font-normal text-muted-foreground">/ {number(total)}</span></strong>}
      </div>
      {loading ? <Skeleton className="h-2.5 w-full rounded-full"/> : known ? <div role="progressbar" aria-label={t('profile.visitedProvinces')} aria-valuemin={0} aria-valuemax={total} aria-valuenow={value} className="flex h-2.5 gap-[2px] overflow-hidden rounded-full">
        {Array.from({ length: Math.min(total, 60) }, (_, i) => <span aria-hidden="true" key={i} className={cn('min-w-0 flex-1 rounded-sm', i < Math.floor(value / total * Math.min(total,60)) ? 'bg-primary' : 'bg-primary/12')}/>)}
      </div> : <div aria-hidden="true" className="h-2.5 rounded-full bg-muted"/>}
    </div>
    <div className="flex items-center gap-2">
      <span className="grid size-8 shrink-0 place-items-center rounded-ui-md bg-success/10 text-success"><Globe2 size={16} aria-hidden="true"/></span>
      <span className="min-w-0 flex-1 text-ui-caption font-medium text-muted-foreground">{t('profile.visitedCountries')}</span>
      {loading ? <Skeleton className="h-4 w-6"/> : <strong className="text-ui-label tabular-nums">{number(data?.countriesCount)}</strong>}
    </div>
  </div>
}

export function JourneyLoading({ children, className }: { children: React.ReactNode; className?: string }) {
  const t = useUiTranslation()
  return <div role="status" aria-busy="true" aria-label={t('common.loading')} className={cn('grid min-w-0 gap-3', className)}>{children}</div>
}
export function JourneyHeroSkeleton({ stats = true }: { stats?: boolean }) {
  return <div className={card}>
    <div className={cn(heroShimmer, 'relative isolate flex min-h-64 flex-col justify-between p-5 sm:min-h-[386px] sm:p-6')} aria-hidden="true">
      <div className="flex items-center justify-between gap-3"><div className="flex min-w-0 flex-1 items-center gap-2"><Skeleton className="size-7 shrink-0 rounded-full"/><Skeleton className="h-5 w-36 max-w-[75%] rounded-full"/></div><Skeleton className="h-10 w-24 shrink-0 rounded-ui-lg"/></div>
      <div className="flex items-end justify-between gap-3">
        <div className="grid min-w-0 flex-1 gap-3">
          <Skeleton className="h-10 w-3/5 max-w-64 rounded-full"/>
          <div className="flex items-center gap-2"><MapPin className="shrink-0 text-card/80" size={17}/><Skeleton className="h-4 w-2/5 rounded-full"/><ChevronRight className="text-card/80" size={16}/></div>
          <div className="flex h-5 max-w-56 items-center gap-1">{Array.from({length:6},(_,i)=><Skeleton key={i} className={cn('h-1 rounded-full',i===0?'flex-[1.5]':'flex-1 opacity-70')}/>)}</div>
        </div>
        <div className="mb-2 flex shrink-0 gap-2">{[ChevronLeft,ChevronRight].map((Icon,i)=><span key={i} data-shimmer className={cn(shimmer, 'grid size-10 place-items-center rounded-full text-muted-foreground')}><Icon size={20}/></span>)}</div>
      </div>
    </div>
    {stats && <div className="grid grid-cols-2 gap-y-3 py-4 @min-[550px]:grid-cols-4">{Array.from({length:4},(_,i)=><div key={i} className={cn('grid gap-2 px-5',i%2===1&&'border-s border-border-subtle',i===2&&'@min-[550px]:border-s @min-[550px]:border-border-subtle')}><Skeleton className="h-7 w-10 rounded-lg"/><Skeleton className="h-4 w-3/4 rounded-full"/></div>)}</div>}
  </div>
}
export function JourneyCardsSkeleton({ kind = 'places', count = 3 }: { kind?: 'places' | 'memories' | 'trips' | 'badges' | 'rows'; count?: number }) {
  return <div className={cn('grid min-w-0 gap-3', kind === 'rows' || kind === 'trips' ? 'grid-cols-1' : 'grid-cols-2 @min-[650px]:grid-cols-3', kind === 'badges' && '@min-[850px]:grid-cols-4')}>
    {Array.from({length:count},(_,i)=><div key={i} className={cn(card, kind === 'rows' && 'flex items-center gap-3 p-3', kind === 'trips' && '@min-[660px]:grid @min-[660px]:grid-cols-[43%_1fr]')}>
      {kind === 'rows' ? <Skeleton className="size-14 shrink-0 rounded-ui-md"/> : <Skeleton className={cn('w-full rounded-none', kind === 'places' ? 'h-60' : kind === 'badges' ? 'h-24' : kind === 'trips' ? 'min-h-44 @min-[660px]:min-h-[258px]' : 'aspect-[1.4]')}/>}
      {kind !== 'memories' && <div className={cn('grid min-w-0 gap-2 p-3',kind === 'rows' && 'flex-1 p-0',kind === 'trips' && 'content-center p-5')}><Skeleton className="h-5 w-3/4 rounded-full"/><Skeleton className="h-3 w-1/2 rounded-full"/>{kind === 'trips' && <Skeleton className="h-4 w-2/3"/>}</div>}
    </div>)}
  </div>
}
function PanelSkeleton({ journal = false }: { journal?: boolean }) {
  return <div className={cn(card,'grid content-start gap-3 p-4')}><div className="flex justify-between"><Skeleton className="h-5 w-32"/><Skeleton className="h-5 w-12"/></div>{journal ? <JourneyCardsSkeleton kind="rows" count={2}/> : <><Skeleton className="h-32 w-full rounded-ui-lg"/><Skeleton className="h-4 w-2/3"/></>}</div>
}
export function JourneyContentSkeleton({ tab = 'overview' }: { tab?: string }) {
  return <JourneyLoading>
    {tab === 'overview' ? <><div className={split}><JourneyHeroSkeleton/><div className="grid gap-4"><PanelSkeleton/><PanelSkeleton journal/></div></div><div className={split}><div className={cn(card,'grid gap-3 p-4')}><Skeleton className="h-5 w-36"/><JourneyCardsSkeleton kind="memories"/></div><PanelSkeleton journal/></div></> :
      tab === 'year' ? <JourneyHeroSkeleton/> :
      tab === 'timeline' ? <div className="grid gap-4 @min-[760px]:grid-cols-[28%_1fr]"><PanelSkeleton journal/><div className={cn(card,'grid gap-4 p-5')}><Skeleton className="h-8 w-2/3"/><Skeleton className="aspect-video w-full"/><Skeleton className="h-4 w-full"/><Skeleton className="h-4 w-3/4"/></div></div> :
      tab === 'passport' ? <><JourneyHeroSkeleton stats={false}/><JourneyCardsSkeleton kind="badges" count={4}/></> :
      <><div className="flex gap-2"><Skeleton className="h-9 w-24 rounded-full"/><Skeleton className="h-9 w-24 rounded-full"/><Skeleton className="h-9 w-20 rounded-full"/></div><JourneyCardsSkeleton kind={tab === 'trips' ? 'trips' : tab === 'memories' ? 'memories' : tab === 'badges' ? 'badges' : tab === 'collections' ? 'rows' : 'places'} count={tab === 'badges' ? 8 : 3}/></>}
  </JourneyLoading>
}
export function JourneyPageSkeleton({ tab }: { tab?: string }) {
  return <div className="@container flex min-h-0 min-w-0 flex-1 flex-col bg-background">
    <div aria-hidden="true" className="flex items-center justify-between gap-4 border-b border-border-subtle bg-card p-4"><Skeleton className="h-7 w-28"/><Skeleton className="hidden h-10 w-1/3 sm:block"/><Skeleton className="h-10 w-24"/></div>
    <div className="mx-auto grid w-full max-w-[1420px] @container gap-4 p-4 @min-[960px]:grid-cols-[250px_minmax(0,1fr)]">
      <aside aria-hidden="true" className={cn(card,'hidden h-fit gap-4 p-4 @min-[960px]:grid')}><Skeleton className="h-12 w-full"/>{Array.from({length:8},(_,i)=><Skeleton key={i} className="h-9 w-full"/>)}<JourneyProgress data={null} loading/></aside>
      <div aria-hidden="true" className="flex gap-2 overflow-hidden @min-[960px]:hidden">{Array.from({length:5},(_,i)=><Skeleton key={i} className="h-9 w-24 shrink-0 rounded-full"/>)}</div>
      <div className="@container grid min-w-0 gap-4"><Skeleton className="h-8 w-40"/><JourneyContentSkeleton tab={tab}/></div>
    </div>
  </div>
}
