import '../styles/post-extras.css'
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

export default function FeedFilters({
  isProfileDesktop, filter, onHostMount, onActiveMount, onPillMount, setFilter, onCloseCommunities, onRefresh,
}: FeedFiltersProps) {
  const trUi = useUiTranslation()

  function chooseFilter(next: FeedFilter) {
    onCloseCommunities()
    setFilter(next)
  }

  return isProfileDesktop ? (
    <div className="social-feed-filter-bar" role="group" aria-label={trUi("feed.feedFilter")}>
      <div className="social-feed-filter-options">
        <button type="button" aria-pressed={filter === 'all'} onClick={() => chooseFilter('all')}>
          Dành cho bạn
        </button>
        <button type="button" aria-pressed={filter === 'following'} onClick={() => chooseFilter('following')}>
          Đang theo dõi
        </button>
        <button type="button" aria-pressed={filter === 'nearby'} onClick={() => chooseFilter('nearby')}>{trUi("feed.nearby")}</button>
        {filter === 'saved' && <button type="button" aria-pressed={true}>{trUi("common.saved")}</button>}
      </div>
      <button className="social-feed-refresh" type="button" onClick={onRefresh}>
        <RefreshCw size={15} aria-hidden="true" />
        {filter === 'saved' ? 'Bài đã lưu' : 'Bài viết mới'}
      </button>
    </div>
  ) : (
    <div className="soco-feed-section-label soco-feed-posts-label feed-filter-aligned">
      <div ref={onHostMount} className="feed-filter-tabs sliding-pill-host" role="group" aria-label={trUi("feed.feedFilter")}>
        <span ref={onPillMount} className="sliding-pill feed-filter-active-pill" aria-hidden="true" />
        <button ref={filter === 'all' ? onActiveMount : undefined} type="button"
          aria-pressed={filter === 'all'} onClick={() => chooseFilter('all')}>{trUi("feed.forYou")}</button>
        <button ref={filter === 'nearby' ? onActiveMount : undefined} type="button" aria-pressed={filter === 'nearby'} onClick={() => chooseFilter('nearby')}>{trUi("feed.nearby")}</button>
        <button ref={filter === 'saved' ? onActiveMount : undefined} type="button"
          aria-pressed={filter === 'saved'} onClick={() => chooseFilter('saved')}>{trUi("common.saved")}</button>
      </div>
    </div>
  )
}
