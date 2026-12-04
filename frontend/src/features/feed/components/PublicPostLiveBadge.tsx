import { useEffect, useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { Post } from '../types'

const LIVE_DURATION_MS = 5 * 60 * 1000

export function PublicPostLiveBadge({ post }: { post: Pick<Post, 'createdAt' | 'visibility' | 'communityId' | 'photoSource' | 'cameraCapturedAt' | 'attachments'> }) {
  if (post.visibility !== 'public' || post.communityId || post.photoSource !== 'camera' || !post.cameraCapturedAt || post.attachments?.length !== 1 || post.attachments[0].kind !== 'image') return null
  const ageAtPublish = Date.parse(post.createdAt) - Date.parse(post.cameraCapturedAt)
  if (!Number.isFinite(ageAtPublish) || ageAtPublish < -15_000 || ageAtPublish > LIVE_DURATION_MS) return null
  return <LiveBadge key={post.createdAt} createdAt={post.createdAt} />
}

function LiveBadge({ createdAt }: { createdAt: string }) {
  const t = useUiTranslation()
  const publishedAt = Date.parse(createdAt)
  const expiresAt = publishedAt + LIVE_DURATION_MS
  const [live, setLive] = useState(() => {
    const now = Date.now()
    return publishedAt <= now && now < expiresAt
  })

  useEffect(() => {
    if (!live) return
    const expire = () => {
      if (Date.now() >= expiresAt) setLive(false)
    }
    const timeout = window.setTimeout(() => setLive(false), Math.max(0, expiresAt - Date.now()))
    document.addEventListener('visibilitychange', expire)
    return () => {
      window.clearTimeout(timeout)
      document.removeEventListener('visibilitychange', expire)
    }
  }, [expiresAt, live])

  if (!live) return null
  return (
    <span data-slot="public-post-live" title={t('feed.justPosted')} className="ml-1.5 inline-flex shrink-0 items-center gap-1 whitespace-nowrap rounded-ui-sm bg-danger/10 px-1.5 py-0.5 align-middle text-[10px] font-semibold leading-none text-danger">
      <span aria-hidden="true" className="size-1.5 shrink-0 rounded-full bg-danger motion-safe:animate-pulse" />
      {t('feed.liveBadge')}
    </span>
  )
}