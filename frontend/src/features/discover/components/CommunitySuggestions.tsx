import { Skeleton } from '@/shared/ui/skeleton'
import { communityPath } from '@/shared/utils/communityPath'
import { Link } from 'react-router-dom'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { sideCardClass, sideCardHeaderClass, sideCardHeadingClass, sideCardLinkClass, sideCardLinkLabelClass } from '@/shared/ui/sideCardStyles'
import { UsersRound, ShieldCheck } from 'lucide-react'
import type { ExploreCommunitiesState } from '../types'
import type { PublicCommunity } from '../api/explore'
import hills from '@/shared/assets/travel/p4.webp'
import sea from '@/shared/assets/travel/p5.webp'
import town from '@/shared/assets/travel/yellow.webp'
import lake from '@/shared/assets/travel/p0.webp'

const covers = [hills, town, sea, lake]

type Props = {
  communities?: ExploreCommunitiesState
  items?: PublicCommunity[]
  joinedItems?: Array<{ id: number; name: string; memberCount: number; avatarUrl?: string }>
  onOpenJoined?: (id: number) => void
  showMore?: boolean
  title?: string
  onViewAll?: () => void
}

export default function CommunitySuggestions({ communities, items, showMore, joinedItems, onOpenJoined, title: customTitle, onViewAll }: Props) {
  const trUi = useUiTranslation()
  const title = customTitle ?? trUi(joinedItems ? 'feed.yourCommunities' : 'common.ui.activeCommunities')

  if (joinedItems) return <section className={`social-feed-side-card social-feed-my-communities ${sideCardClass}`} aria-label={title}>
    <header className={sideCardHeaderClass}><h2 className={sideCardHeadingClass}>{title}</h2>{onViewAll && <button type="button" className={sideCardLinkClass} onClick={onViewAll}><span className={sideCardLinkLabelClass}>{trUi("common.seeAll")}</span></button>}</header>
    {joinedItems.length === 0 && <p className="social-feed-community-empty text-[0.6875rem] text-muted-foreground">{trUi("discover.noCommunities")}</p>}
    <div className="social-feed-community-list mt-3.25 grid gap-1.5">
      {joinedItems.map(group => <button type="button" className="social-feed-community-item flex min-h-13 w-full cursor-pointer items-center gap-2.5 rounded-[0.625rem] border-0 bg-transparent px-2 py-1.5 text-left text-foreground hover:bg-secondary" key={group.id}
        aria-label={trUi("common.ui.openCommunityNamed", { v1: String(group.name) })} onClick={() => onOpenJoined?.(group.id)}>
        <span className="social-feed-community-icon grid size-9.5 flex-[0_0_2.375rem] place-items-center rounded-[0.6875rem] bg-secondary text-primary" aria-hidden="true"><UsersRound size={19} /></span>
        <span className="flex min-w-0 flex-col gap-0.75"><strong className="truncate text-ui-caption">{group.name}</strong><small className="text-[0.6875rem] text-muted-foreground">{trUi('common.countMembers', { count: group.memberCount })}</small></span>
      </button>)}
    </div>
  </section>
  if (!communities) return null
  const visibleItems = items ?? communities.items
  return <section className="explore-communities min-w-0" aria-labelledby="explore-communities-title">
    <div className="explore-section-heading">
      <h2 id="explore-communities-title">{title}</h2>
      {onViewAll && <Button variant="ghost" className="min-h-control-touch px-2 text-primary" onClick={onViewAll}>{trUi("common.seeAll")}</Button>}
    </div>
    {communities.joinMessage && <p className="explore-note" role="status">{communities.joinMessage}</p>}
    {communities.status === 'loading' && visibleItems.length === 0 && <>
      <div className="explore-community-grid" aria-hidden="true">
        {[0, 1, 2].map(id => <Skeleton key={id} className="explore-community-card explore-skeleton motion-reduce:animate-none!" />)}
      </div>
      <p className="text-sm text-muted-foreground" role="status">{trUi('discover.loadingCommunities')}</p>
    </>}
    {communities.status === 'error' && <div className="explore-state" role="alert">
      <p>{communities.error}</p><Button variant="outline" className="min-h-control-touch" onClick={communities.retry}>{trUi("common.retry")}</Button>
    </div>}
    {communities.status === 'ready' && visibleItems.length === 0 && <div className="explore-state">
      <span className="explore-empty-icon" aria-hidden="true"><UsersRound size={22} /></span>
      <div className="explore-empty-copy"><strong>{trUi('discover.noSuggestedCommunities')}</strong><p>{trUi('discover.noMatchingCommunities')}</p></div>
    </div>}
    {visibleItems.length > 0 && <div className="explore-community-grid">
      {visibleItems.map((community, index) => <article key={community.id} className="explore-community-card relative min-h-56 shadow-ui-sm">
        <img alt="" loading="lazy" className="explore-community-strip min-w-0 object-cover" src={covers[index % covers.length]} />
        <div className={'explore-community-icon explore-card-tone-' + index % 4} aria-hidden="true">
          {community.name.trim().charAt(0).toLocaleUpperCase('vi-VN') || <UsersRound size={23} />}
        </div>
        <div className="explore-community-copy">
          <h3><Link className="after:absolute after:inset-0 hover:underline" to={communityPath(community.id)}>{community.name}</Link></h3>
          {typeof community.topic === 'string' && community.topic.trim() && <span className="inline-block max-w-full truncate rounded-full bg-secondary px-2 py-1 text-ui-caption font-medium text-primary">{community.topic}</span>}
          {community.description && <p className="line-clamp-3 wrap-anywhere">{community.description}</p>}
          {community.approval && <span className="flex items-center gap-1 text-ui-caption text-muted-foreground"><ShieldCheck size={14}/>{trUi('discover.approval')}</span>}
          {typeof community.memberCount === 'number' && <small>{trUi("common.countMembers", { count: community.memberCount })}</small>}
        </div>
        {community.role || community.pending
          ? <Link className="relative inline-flex min-h-10 items-center text-sm font-semibold text-primary" to={communityPath(community.id)}>{trUi(community.role ? 'discover.joined' : 'discover.joinPending')}</Link>
          : <Button variant="secondary" className="relative min-h-control-touch" type="button" disabled={communities.joiningId !== null} onClick={() => void communities.join(community.id)}>
          {communities.joiningId === community.id ? trUi("discover.joining") : trUi('discover.join')}
        </Button>}
      </article>)}
    </div>}
    {showMore && communities.next>0 && communities.status==='ready' && <Button variant="outline" className="min-h-control-touch" onClick={communities.retry}>{trUi('feed.communityLoadMore')}</Button>}
    {showMore && communities.status==='loading' && visibleItems.length>0 && <p role="status">{trUi('discover.loadingCommunities')}</p>}
  </section>
}
