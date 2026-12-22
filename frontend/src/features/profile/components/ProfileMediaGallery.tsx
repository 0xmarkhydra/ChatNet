import { useUiTranslation } from '@/shared/i18n/locale'
import ProfileTimelineSkeleton from './ProfileTimelineSkeleton'
import { Image as ImageIcon, Video } from 'lucide-react'
import type { ProfileMediaItem } from '../utils/profileMedia'
import { profileBlankButtonClass, profileBlankButtonWrapClass, profileBlankClass } from './profilePageStyles'

export type { ProfileMediaItem } from '../utils/profileMedia'

type Props = {
  items: ProfileMediaItem[]
  emptyText: string
  postsBusy: boolean
  onOpenPost: (postId: number) => void
  onCreatePost?: () => void
  className?: string
}

export default function ProfileMediaGallery({ items, emptyText, postsBusy, onOpenPost, onCreatePost, className }: Props) {
  const trUi = useUiTranslation()

  return items.length ? (
    <div className={`profile-page-media-grid grid min-w-0 grid-cols-3 gap-3 app-mobile:grid-cols-2 ${className ?? ""}`}>
      {items.map(({ postId, attachment, index }) => (
        <button className="profile-page-media-item relative block aspect-[1.3] w-full cursor-pointer overflow-hidden rounded-[13px] border-0 bg-secondary p-0 [&_img]:size-full [&_img]:object-cover [&_video]:size-full [&_video]:object-cover" type="button" key={`${postId}:${attachment.id ?? attachment.storageRef}:${index}`}
          onClick={() => onOpenPost(postId)} aria-label={trUi("common.ui.viewPostContaining", { v1: String(attachment.name || trUi(attachment.kind === 'image' ? 'common.photos' : 'common.ui.video')) })}>
          {attachment.kind === 'image'
            ? <img src={attachment.url} alt={attachment.name || trUi("feed.postPhoto")} loading="lazy" />
            : <><video src={attachment.url} preload="metadata" muted playsInline aria-label={attachment.name || trUi("feed.postVideo")} /><Video size={23} className="profile-page-video-badge absolute top-2.5 right-2.5 text-white drop-shadow-[0_1px_3px_rgba(0,0,0,.53)]" aria-hidden="true" /></>}
        </button>
      ))}
    </div>
  ) : postsBusy ? <ProfileTimelineSkeleton /> : (
    <div className={profileBlankClass}><ImageIcon size={30} aria-hidden="true" />
      <p>{emptyText}</p>
      {onCreatePost && <span className={profileBlankButtonWrapClass}><button type="button" className={profileBlankButtonClass} onClick={onCreatePost}>{trUi('profile.newPost')}</button></span>}
    </div>
  )

}