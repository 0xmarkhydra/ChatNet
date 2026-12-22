import '../styles/feed-actions.css'
import { useState, type ReactNode } from 'react'
import { ChevronDown, ChevronRight } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { FeedComment, CommentSortOrder } from '../types'
import type { ThreadItemVariant, CommentDetailControlValue } from './commentDetailControls'


export function getCommentThread(comments: FeedComment[], id: number) {
  const byId = new Map(comments.map(comment => [comment.id, comment]))
  const focused = byId.get(id)
  const ancestors: FeedComment[] = []
  const seen = new Set([id])
  let parentId = focused?.parentId
  while (parentId && !seen.has(parentId)) {
    const parent = byId.get(parentId)
    if (!parent) break
    ancestors.unshift(parent)
    seen.add(parentId)
    parentId = parent.parentId
  }
  const children = new Map<number, FeedComment[]>()
  for (const comment of comments) {
    if (!comment.parentId || seen.has(comment.id)) continue
    const list = children.get(comment.parentId) ?? []
    list.push(comment)
    children.set(comment.parentId, list)
  }
  return { focused, ancestors, children }
}

export default function DetailCommentPage({ comments, id, sortOrder, renderComment, controls, composer, pending, pendingParent, extra }: {
  comments: FeedComment[]
  id: number
  sortOrder: CommentSortOrder
  renderComment: (comment: FeedComment, variant: ThreadItemVariant) => ReactNode
  controls: CommentDetailControlValue | null
  composer: ReactNode
  pending: ReactNode
  pendingParent?: number | null
  extra: ReactNode
}) {
  const t = useUiTranslation()
  const [expanded, setExpanded] = useState<Set<number>>(() => new Set())
  const { focused, ancestors, children } = getCommentThread(comments, id)
  const ordered = (items: FeedComment[]) => [...items].sort((a, b) => sortOrder === 'engagement' ? ((b.likes ?? 0) + (b.threadReplyCount ?? 0)) - ((a.likes ?? 0) + (a.threadReplyCount ?? 0)) || b.id - a.id : sortOrder === 'newest' ? b.id - a.id : a.id - b.id)
  const direct = ordered(children.get(id) ?? [])
  const hasReplies = direct.length > 0 || Boolean(pending && pendingParent === id)
  const likes = Math.max(0, focused?.likes ?? 0)
  function renderBranch(root: FeedComment) {
    const branch: FeedComment[] = []
    const seen = new Set([root.id])
    const queue = ordered(children.get(root.id) ?? [])
    while (queue.length) {
      const next = queue.shift()!
      if (seen.has(next.id)) continue
      seen.add(next.id)
      branch.push(next)
      queue.unshift(...ordered(children.get(next.id) ?? []))
    }
    const all = expanded.has(root.id)
    const visible = all ? branch : branch.slice(0, 1)
    return <div key={root.id} className="px-4 py-4" data-slot="detail-reply-branch">
      <div className="relative">{renderComment(root, 'reply')}
        {visible.length > 0 && <span aria-hidden="true" className="pointer-events-none absolute left-5 top-12 bottom-0 border-l-2 border-border-subtle"/>}
      </div>
      {visible.length > 0 && <div className="relative ml-11 grid gap-3 pt-3 before:absolute before:-left-6 before:top-0 before:h-4 before:w-5 before:rounded-bl-2xl before:border-b-2 before:border-l-2 before:border-border-subtle before:content-['']">
        {visible.map((item, index) => <div key={item.id} className="relative">
          {renderComment(item, 'reply')}
          {index < visible.length - 1 && <span aria-hidden="true" className="pointer-events-none absolute left-5 top-12 -bottom-3 border-l-2 border-border-subtle"/>}
        </div>)}
        {branch.length > 1 && <button type="button" aria-expanded={all} onClick={() => setExpanded(current => { const next = new Set(current); if (next.has(root.id)) next.delete(root.id); else next.add(root.id); return next })} className="detail-reply-expand inline-flex w-fit items-center gap-2 border-0 bg-transparent p-0 text-muted-foreground"><ChevronDown size={16}/><span className="text-ui-label">{t(all ? 'feed.hideReplies' : 'feed.showMoreReplies', { count: branch.length - 1 })}</span></button>}
      </div>}
    </div>
  }
  return <section className="flex min-w-0 flex-col app-mobile:flex-1" data-slot="detail-comment-page" aria-label={t('feed.comment')}>
    {!focused ? <p role="status" className="p-4 text-muted-foreground">{t('feed.noComments')}</p> : <>
      <div className="grid px-4" data-slot="comment-ancestors">
        {ancestors.map(comment => <div key={comment.id} className="relative min-w-0 pb-4">
          {renderComment(comment, 'ancestor')}
          <span aria-hidden="true" className="pointer-events-none absolute bottom-1 left-5 top-12 border-l-2 border-border-subtle"/>
        </div>)}
      </div>
      <div className="px-4 py-3" data-slot="focused-comment">{renderComment(focused, 'focused')}</div>
      {(hasReplies || likes > 0) && <div data-slot="comment-detail-controls" className={`flex items-center gap-2 border-t border-border-subtle px-4 py-3 ${hasReplies ? "border-b" : ""}`}>
        {hasReplies && controls?.sort}
        {likes > 0 && controls && <button type="button" onClick={() => controls.openActivity(focused)} className="detail-activity-link ml-auto inline-flex w-auto min-w-0 items-center gap-1 border-0 bg-transparent p-0 text-muted-foreground hover:underline"><span className="text-ui-body font-normal">{t("feed.viewActivity")}</span><ChevronRight size={16} aria-hidden="true"/></button>}
      </div>}
      <div className="grid content-start divide-y divide-border-subtle app-mobile:flex-1" data-slot="comment-direct-replies">
        {direct.map(renderBranch)}
        {pendingParent === id && pending && <div className="px-4 py-4">{pending}</div>}

      </div>
      {composer}
      {extra}
    </>}
  </section>
}
