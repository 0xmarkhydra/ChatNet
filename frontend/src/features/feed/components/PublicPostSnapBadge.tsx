import { Camera } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { Post } from '../types'

/** SNAP identifies the persisted capture source, not the age of the post. */
export function PublicPostSnapBadge({ post }: { post: Pick<Post, 'createdAt' | 'visibility' | 'communityId' | 'photoSource' | 'cameraCapturedAt' | 'attachments'> }) {
  const t = useUiTranslation()
  if (post.visibility !== 'public' || post.communityId || post.photoSource !== 'camera' || !post.cameraCapturedAt || post.attachments?.length !== 1 || post.attachments[0].kind !== 'image') return null
  const capturedAt = Date.parse(post.cameraCapturedAt)
  const publishedAt = Date.parse(post.createdAt)
  if (!Number.isFinite(capturedAt) || !Number.isFinite(publishedAt) || capturedAt > publishedAt + 15_000) return null
  return (
    <span data-slot="public-post-snap" title={t('feed.snapBadgeHint')} className="ml-1.5 inline-flex shrink-0 items-center gap-1 whitespace-nowrap rounded-ui-sm bg-primary/10 px-1.5 py-0.5 align-middle text-ui-micro font-semibold leading-none text-primary">
      <Camera size={11} aria-hidden="true" className="shrink-0" />
      {t('feed.snapBadge')}
    </span>
  )
}
