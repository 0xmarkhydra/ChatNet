import { useRef, useState, type FormEvent } from 'react'
import { ImagePlus, X } from 'lucide-react'
import { useApi } from '@/shared/context/ApiContext'
import { useSession } from '@/shared/context/SessionContext'
import { useUiTranslation } from '@/shared/i18n/locale'
import { createSessionMutationEngine } from '@/shared/lib/mutationEngine'
import type { MediaAttachment } from '@/shared/utils/media'
import { submitPost } from '../api/posts'
import type { Board } from '../hooks/useCommunityPage'
import type { Post } from '../types'

export type BoardUpload = (files: File[], scope: 'feed') => Promise<MediaAttachment[]>

type Props = { board: Board; upload: BoardUpload; uploading: boolean; onPublished: (post: Post) => void }

export default function CommunityComposer({ board, upload, uploading, onPublished }: Props) {
  const t = useUiTranslation()
  const { apiFetch } = useApi()
  const { session, sessionRef } = useSession()
  const [engine] = useState(createSessionMutationEngine)
  const [text, setText] = useState('')
  const [attachments, setAttachments] = useState<MediaAttachment[]>([])
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<'media' | 'publish' | null>(null)
  const lock = useRef(false)
  const input = useRef<HTMLInputElement>(null)
  const disabled = busy || uploading

  async function add(files: File[]) {
    if (disabled || lock.current || !files.length) return
    if (files.length + attachments.length > 12 || files.some(file => !file.size || !/^(image|video)\//.test(file.type))) {
      setError('media')
      return
    }
    lock.current = true
    setError(null)
    try {
      const items = await upload(files, 'feed')
      setAttachments(current => [...current, ...items])
    } catch { setError('media') }
    finally { lock.current = false }
  }

  async function publish(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const content = text.trim()
    if (disabled || lock.current || (!content && !attachments.length) || !board.role) return
    const form = event.currentTarget
    const sessionId = session.sessionId
    const isCurrent = () => form.isConnected && sessionRef.current?.sessionId === sessionId
    setError(null)
    lock.current = true
    setBusy(true)
    try {
      const post = await engine.runFeedCreate('community:' + board.id + ':' + sessionId, {
        feedScope: { accountId: session.user.id, sessionId },
        isCurrent, preview: () => {}, rollback: () => {}, commit: () => {},
        request: async (key, withReplay) => {
          if (!isCurrent()) throw new Error()
          const response = await submitPost(withReplay(apiFetch), {
            content, communityId: board.id, visibility: 'private', attachments, background: '',
          }, key)
          if (!response.ok) throw new Error()
          const value = await response.json() as Post
          if (!Number.isSafeInteger(value.id) || value.id < 1 || value.communityId !== board.id) throw new Error()
          return value
        },
      })
      if (isCurrent()) {
        setText('')
        setAttachments([])
        onPublished(post)
      }
    } catch {
      if (isCurrent()) setError('publish')
    } finally {
      lock.current = false
      setBusy(false)
    }
  }

  return <form onSubmit={publish} className="px-4 pt-4">
    <textarea className="w-full resize-y rounded-2xl border border-border bg-muted/30 px-4 py-3 text-base focus:border-primary"
      rows={2} maxLength={5000} value={text} disabled={busy} aria-label={t('feed.postContent')}
      placeholder={t('feed.boardPrompt', { name: board.name })} onChange={e => setText(e.target.value)}
      onPaste={event => {
        const files = Array.from(event.clipboardData.files).filter(file => file.type.startsWith('image/'))
        if (files.length) { event.preventDefault(); void add(files) }
      }} />
    {!!attachments.length && <div className="flex flex-wrap gap-2 py-2">
      {attachments.map((file, index) => <div className="relative overflow-hidden rounded-xl bg-muted" key={file.storageRef + ':' + index}>
        {file.kind === 'image' ? <img src={file.url} alt={file.name} className="size-20 object-cover" /> :
          <video className="size-20 object-cover" src={file.url} muted playsInline preload="metadata" />}
        <button type="button" disabled={disabled} className="absolute top-0 right-0 grid size-8 place-items-center rounded-full bg-card" aria-label={t('common.close') + ' ' + file.name}
          onClick={() => setAttachments(items => items.filter((_, i) => i !== index))}><X size={16} /></button>
      </div>)}
    </div>}
    {error && <p role="alert" className="py-1 text-sm text-destructive">{t(error === 'media' ? 'feed.boardMedia' : 'feed.composerDraftHint')}</p>}
    <div className="mt-1 flex items-center justify-between gap-2">
      <input hidden ref={input} type="file" multiple accept="image/*,video/*" onChange={e => {
        const files = Array.from(e.target.files ?? [])
        e.target.value = ''
        void add(files)
      }} />
      <button type="button" className="inline-flex min-h-10 items-center gap-2 text-sm font-medium text-primary" disabled={disabled || attachments.length >= 12} onClick={() => input.current?.click()}>
        <ImagePlus size={19} />{t(uploading ? 'common.processing' : 'feed.addMedia')}
      </button>
      <button className="min-h-10 rounded-full bg-primary px-5 text-sm font-bold text-primary-foreground disabled:opacity-50" disabled={disabled || (!text.trim() && !attachments.length)}>
        {t(busy ? 'feed.posting' : 'feed.publishShort')}
      </button>
    </div>
  </form>
}
