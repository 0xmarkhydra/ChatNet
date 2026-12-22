import { Link } from 'react-router-dom'
import { ArrowRight, Hash, MapPin, MessagesSquare } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { sideCardClass, sideCardHeadingClass } from '@/shared/ui/sideCardStyles'

const shortcuts = [
  { to: '/discover?tab=places', label: 'feed.discoverPlaces', hint: 'feed.discoverPlacesHint', icon: MapPin, tone: 'bg-composer-location/10 text-composer-location' },
  { to: '/discover?tab=topics', label: 'feed.discoverTopics', hint: 'feed.discoverTopicsHint', icon: Hash, tone: 'bg-secondary text-primary' },
  { to: '/discover?tab=posts', label: 'feed.discoverPosts', hint: 'feed.discoverPostsHint', icon: MessagesSquare, tone: 'bg-composer-media/10 text-composer-media' },
] as const

/** Sidebar bridge from Feed to Discover. A nav landmark keeps the section list untouched. */
export default function FeedDiscoverCard() {
  const trUi = useUiTranslation()
  return <nav className={`social-feed-side-card grid min-w-0 gap-ui-2 ${sideCardClass}`} aria-label={trUi('feed.discoverTitle')}>
    <h2 className={`flex min-w-0 items-center justify-between gap-ui-2 ${sideCardHeadingClass}`}>
      {trUi('feed.discoverTitle')}
      <Link to="/discover" className="inline-flex items-center gap-1 rounded-ui-sm text-ui-caption font-semibold text-primary no-underline hover:underline focus-visible:outline-2 focus-visible:outline-ring">
        {trUi('feed.openDiscover')}<ArrowRight size={14} aria-hidden="true" />
      </Link>
    </h2>
    <ul className="m-0 grid list-none gap-ui-1 p-0">
      {shortcuts.map(({ to, label, hint, icon: Icon, tone }) => <li key={to}>
        <Link to={to} className="flex min-h-control-touch min-w-0 items-center gap-ui-2 rounded-ui-md p-1.5 text-foreground no-underline hover:bg-secondary focus-visible:outline-2 focus-visible:outline-ring">
          <span className={`grid size-9 shrink-0 place-items-center rounded-ui-sm ${tone}`} aria-hidden="true"><Icon size={17} /></span>
          <span className="grid min-w-0 gap-0.5">
            <strong className="text-ui-label font-semibold">{trUi(label)}</strong>
            <small className="truncate text-ui-caption text-muted-foreground">{trUi(hint)}</small>
          </span>
        </Link>
      </li>)}
    </ul>
  </nav>
}
