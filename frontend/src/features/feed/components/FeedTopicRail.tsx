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
      <h2 id="feed-topics-title" className="flex min-w-0 items-center gap-ui-2 text-ui-label font-semibold text-foreground">
        <span className="grid size-7 shrink-0 place-items-center rounded-full bg-composer-location/10 text-composer-location" aria-hidden="true">
          <Flame size={15} />
        </span>
        <span className="truncate">{trUi('feed.trendingTopics')}</span>
      </h2>
      <Link to="/discover?tab=topics" className="inline-flex shrink-0 items-center gap-1 rounded-ui-sm px-1 text-ui-caption font-semibold text-primary no-underline hover:underline focus-visible:outline-2 focus-visible:outline-ring">
        {trUi('common.seeAll')}<ArrowRight size={14} aria-hidden="true" />
      </Link>
    </div>
    <ul className="m-0 flex min-w-0 list-none flex-wrap gap-1.5 p-0">
      {topics.map(topic => {
        const stats = trUi('feed.topicStats', {
          posts: formatUiNumber(topic.postCount, locale),
          authors: formatUiNumber(topic.authorCount, locale),
        })
        return <li key={topic.key} className="min-w-0">
          <Link to={'/discover?' + new URLSearchParams({ tab: 'topics', topic: topic.key })} title={stats}
            className="group inline-flex max-w-full items-center gap-1.5 whitespace-nowrap rounded-full border border-border bg-secondary/60 py-1 pl-2.5 pr-2 text-ui-caption text-foreground no-underline transition-colors hover:border-primary/40 hover:bg-secondary focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring motion-reduce:transition-none">
            <span className="min-w-0 max-w-44 truncate font-semibold text-ui-label"># {topic.name}</span>
            {topic.postCount > 0 && <span aria-hidden="true" className="shrink-0 tabular-nums text-muted-foreground">· {formatUiNumber(topic.postCount, locale)}</span>}
            <span className="sr-only">{stats}</span>
          </Link>
        </li>
      })}
    </ul>
  </section>
}
