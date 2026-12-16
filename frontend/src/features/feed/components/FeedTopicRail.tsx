import { Link } from 'react-router-dom'
import { ArrowRight, Flame } from 'lucide-react'
import { useUiTranslation, useUiLocale, formatUiNumber } from '@/shared/i18n/locale'
import type { ApiRequest } from '../../../shared/types/api'
import { useFeedTopics } from '../hooks/useFeedTopics'

/**
 * Travel topic rail under the composer. It is the visible bridge from Feed to
 * Discover: every chip opens the matching topic inside Discover.
 */
export default function FeedTopicRail({ request }: { request: ApiRequest }) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const { topics, error, retry } = useFeedTopics(request, true)
  if (!topics.length) {
    if (!error) return null
    return <div role="alert" className="flex min-w-0 flex-wrap items-center gap-ui-2 border-b border-border-subtle bg-card px-ui-4 py-ui-2 text-ui-caption text-muted-foreground">
      {trUi('feed.trendingFailed')}
      <button type="button" className="font-semibold text-primary hover:underline" onClick={retry}>{trUi('common.retry')}</button>
    </div>
  }
  return <section className="grid min-w-0 gap-ui-2 border-b border-border-subtle bg-card px-ui-4 py-ui-3" aria-labelledby="feed-topics-title">
    <div className="flex min-w-0 items-center justify-between gap-ui-2">
      <h2 id="feed-topics-title" className="flex min-w-0 items-center gap-1.5 text-ui-label font-semibold text-foreground">
        <Flame size={16} className="shrink-0 text-composer-location" aria-hidden="true" />
        {trUi('feed.trendingTopics')}
      </h2>
      <Link to="/discover?tab=topics" className="inline-flex shrink-0 items-center gap-1 rounded-ui-sm px-1 text-ui-caption font-semibold text-primary no-underline hover:underline focus-visible:outline-2 focus-visible:outline-ring">
        {trUi('common.seeAll')}<ArrowRight size={14} aria-hidden="true" />
      </Link>
    </div>
    <ul className="flex min-w-0 snap-x snap-mandatory list-none gap-ui-2 overflow-x-auto pb-1 [scrollbar-width:thin]">
      {topics.map(topic => <li key={topic.key} className="snap-start">
        <Link to={'/discover?' + new URLSearchParams({ tab: 'topics', topic: topic.key })}
          className="inline-flex min-h-control-touch items-center gap-1.5 rounded-full border border-border bg-secondary px-ui-3 text-ui-label font-medium text-foreground no-underline hover:border-primary hover:text-primary focus-visible:outline-2 focus-visible:outline-ring">
          <span className="wrap-anywhere"># {topic.name}</span>
          {topic.postCount > 0 && <small className="text-ui-caption text-muted-foreground">{formatUiNumber(topic.postCount, locale, { notation: 'compact' })}</small>}
        </Link>
      </li>)}
    </ul>
  </section>
}
