import { useUiTranslation } from '@/shared/i18n/locale'
import type { Dispatch, SetStateAction } from 'react'
import { RefreshCw } from 'lucide-react'

type FeedFilter = 'all' | 'following' | 'nearby' | 'saved'

export type FeedFiltersProps = {
  isProfileDesktop: boolean
  filter: FeedFilter
  onHostMount: (node: HTMLDivElement | null) => void
  onActiveMount: (node: HTMLButtonElement | null) => void
  onPillMount: (node: HTMLSpanElement | null) => void
  setFilter: Dispatch<SetStateAction<FeedFilter>>
  onCloseCommunities: () => void
  onRefresh: () => void
}

const tabClass = 'group min-h-8.75 flex-none cursor-pointer rounded-[0.6875rem] border-0 bg-transparent px-3.5 text-muted-foreground hover:bg-background aria-pressed:bg-secondary aria-pressed:text-primary'
const tabLabelClass = 'text-ui-caption font-[650] group-aria-pressed:font-[750]'
const compactTabClass = 'group rounded-[--spacing(2.25)] border-0 bg-transparent px-2.5 py-1.75 text-muted-foreground aria-pressed:text-primary'
const compactLabelClass = 'text-[length:var(--text-xs)] group-aria-pressed:font-bold'

export default function FeedFilters({
  isProfileDesktop, filter, onHostMount, onActiveMount, onPillMount, setFilter, onCloseCommunities, onRefresh,
}: FeedFiltersProps) {
  const trUi = useUiTranslation()

  function chooseFilter(next: FeedFilter) {
    onCloseCommunities()
    setFilter(next)
  }

  return isProfileDesktop ? (
    <div className="social-feed-filter-bar flex min-h-12.5 items-center justify-between gap-2 rounded-ui-lg border border-solid border-border-subtle bg-card px-2.25 py-1.5 shadow-[0_3px_16px_rgba(30,51,96,0.035)]" role="group" aria-label={trUi("feed.feedFilter")}>
      <div className="social-feed-filter-options flex min-w-0 items-center gap-2.25 overflow-x-auto [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
        <button type="button" className={tabClass} aria-pressed={filter === 'all'} onClick={() => chooseFilter('all')}>
          <span className={tabLabelClass}>Dành cho bạn</span>
        </button>
        <button type="button" className={tabClass} aria-pressed={filter === 'following'} onClick={() => chooseFilter('following')}>
          <span className={tabLabelClass}>Đang theo dõi</span>
        </button>
        <button type="button" className={tabClass} aria-pressed={filter === 'nearby'} onClick={() => chooseFilter('nearby')}><span className={tabLabelClass}>{trUi("feed.nearby")}</span></button>
        {filter === 'saved' && <button type="button" className={tabClass} aria-pressed={true}><span className={tabLabelClass}>{trUi("common.saved")}</span></button>}
      </div>
      <button className="social-feed-refresh inline-flex min-h-7.75 flex-none cursor-pointer items-center justify-center gap-1.5 border-0 bg-transparent px-2.25 text-primary" type="button" onClick={onRefresh}>
        <RefreshCw size={15} aria-hidden="true" />
        <span className="text-ui-caption">{filter === 'saved' ? 'Bài đã lưu' : 'Bài viết mới'}</span>
      </button>
    </div>
  ) : (
    <div className="soco-feed-section-label soco-feed-posts-label justify-end">
      <div ref={onHostMount} className="feed-filter-tabs sliding-pill-host flex gap-1.25 rounded-xl border border-solid border-border-subtle bg-surface-page p-0.75" role="group" aria-label={trUi("feed.feedFilter")}>
        <span ref={onPillMount} className="sliding-pill feed-filter-active-pill rounded-[--spacing(2.25)] bg-card shadow-[0_1px_6px_rgba(42,76,138,0.125)]" aria-hidden="true" />
        <button ref={filter === 'all' ? onActiveMount : undefined} type="button" className={compactTabClass}
          aria-pressed={filter === 'all'} onClick={() => chooseFilter('all')}><span className={compactLabelClass}>{trUi("feed.forYou")}</span></button>
        <button ref={filter === 'nearby' ? onActiveMount : undefined} type="button" className={compactTabClass} aria-pressed={filter === 'nearby'} onClick={() => chooseFilter('nearby')}><span className={compactLabelClass}>{trUi("feed.nearby")}</span></button>
        <button ref={filter === 'saved' ? onActiveMount : undefined} type="button" className={compactTabClass}
          aria-pressed={filter === 'saved'} onClick={() => chooseFilter('saved')}><span className={compactLabelClass}>{trUi("common.saved")}</span></button>
      </div>
    </div>
  )
}