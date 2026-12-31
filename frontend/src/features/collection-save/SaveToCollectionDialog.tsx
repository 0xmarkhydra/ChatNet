import { useContext, useEffect, useRef, useState } from 'react'
import { Check, Globe2, LockKeyhole, Plus } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Input } from '@/shared/ui/input'
import { Dialog, DialogContent, DialogDescription, DialogTitle } from '@/shared/ui/dialog'
import { ModalPortalContext } from '@/shared/ui/modalPortalContext'
import { SessionContext } from '@/shared/context/SessionContext'
import { useUiTranslation } from '@/shared/i18n/locale'
import { useLatest } from '@/shared/hooks/useLatest'
import type { ApiRequest } from '@/shared/types/api'
import { ownCollectionPath, readCollections, readCollectionItems, writeTravelResource, TravelRequestError, type Collection, type TravelReference } from '@/shared/api/travelCollections'

type Props = { request: ApiRequest; reference: TravelReference; title: string; onClose: () => void; onSaved?: (message: string) => void }

async function contains(request: ApiRequest, username: string, board: string, ref: TravelReference, signal: AbortSignal) {
  let cursor: string | undefined
  const seen = new Set<string>()
  do {
    const page = await readCollectionItems(request, username, board, signal, cursor)
    if (page.items.some(item => item.placeId === ref.placeId && item.postId === ref.postId)) return true
    cursor = page.nextCursor ?? undefined
    if (cursor && seen.has(cursor)) throw Error('Invalid collection cursor')
    if (cursor) seen.add(cursor)
  } while (cursor && !signal.aborted)
  return false
}

export default function SaveToCollectionDialog(props: Props) {
  const context = useContext(SessionContext)
  if (!context) return null
  return <Picker key={context.session.sessionId + ':' + props.reference.placeId + ':' + props.reference.postId}
    {...props} username={context.session.user.username} sessionId={context.session.sessionId} />
}

function Picker({ request, reference, title, onClose, onSaved, username, sessionId }: Props & { username: string; sessionId: string }) {
  const t = useUiTranslation()
  const context = useContext(SessionContext)
  const portal = useContext(ModalPortalContext)
  const api = useLatest(request)
  const [boards, setBoards] = useState<Collection[]>([])
  const [cursor, setCursor] = useState<string | null>(null)
  const [loading, setLoading] = useState(true)
  const [loadError, setLoadError] = useState(false)
  const [revision, setRevision] = useState(0)
  const [busy, setBusy] = useState(false)
  const [failed, setFailed] = useState(false)
  const [draft, setDraft] = useState<Collection | null>(null)
  const [membership, setMembership] = useState<Record<string, 'present' | 'absent' | 'unknown'>>({})
  const [duplicateBoard, setDuplicateBoard] = useState<string | null>(null)
  const { placeId, postId } = reference
  const active = useRef<AbortController | null>(null)
  const loadMore = useRef<AbortController | null>(null)
  const ids = useRef(new Map<string, string>())
  const current = () => context?.sessionRef.current?.sessionId === sessionId

  useEffect(() => {
    const abort = new AbortController()
    void readCollections(api.current, username, abort.signal).then(page => {
      if (!abort.signal.aborted) { setBoards(page.items); setCursor(page.nextCursor); setLoadError(false) }
    }).catch(() => { if (!abort.signal.aborted) setLoadError(true) })
      .finally(() => { if (!abort.signal.aborted) setLoading(false) })
    return () => abort.abort()
  }, [api, username, revision])
  useEffect(() => () => { active.current?.abort(); loadMore.current?.abort() }, [])

  // Check each loaded collection, including paginated items, before enabling selection.
  useEffect(() => {
    if (!boards.length) return
    const abort = new AbortController()
    let index = 0
    async function worker() {
      while (!abort.signal.aborted && index < boards.length) {
        const board = boards[index++]
        let status: 'present' | 'absent' | 'unknown' = 'unknown'
        try {
          status = await contains(api.current, username, board.id, { placeId, postId }, abort.signal) ? 'present' : 'absent'
        } catch { /* A failed read is not proof that the item is absent. Recheck on selection. */ }
        if (!abort.signal.aborted) setMembership(prev => ({ ...prev, [board.id]: status }))
      }
    }
    void Promise.all(Array.from({ length: Math.min(4, boards.length) }, worker))
    return () => abort.abort()
  }, [api, boards, username, placeId, postId])

  async function more() {
    if (!cursor || loadMore.current || active.current) return
    const abort = new AbortController()
    loadMore.current = abort
    setLoading(true); setLoadError(false)
    try {
      const page = await readCollections(api.current, username, abort.signal, cursor)
      if (!abort.signal.aborted && current()) {
        setBoards(prev => [...new Map([...prev, ...page.items].map(b => [b.id, b])).values()])
        setCursor(page.nextCursor === cursor ? null : page.nextCursor)
      }
    } catch { if (!abort.signal.aborted) setLoadError(true) }
    finally { if (!abort.signal.aborted) { loadMore.current = null; setLoading(false) } }
  }

  async function save(board: Collection, create = false) {
    if (active.current || !current() || (create && !board.title.trim())) return
    const abort = new AbortController()
    active.current = abort
    const alive = () => !abort.signal.aborted && current()
    setBusy(true); setFailed(false); setDuplicateBoard(null)
    try {
      if (create) {
        await writeTravelResource(api.current, ownCollectionPath(board.id), { ...board, title: board.title.trim() }, abort.signal)
        if (!alive()) return
        setBoards(prev => [...prev.filter(b => b.id !== board.id), board])
      }
      if (!alive()) return
      let exists = await contains(api.current, username, board.id, reference, abort.signal)
      if (!alive()) return
      if (!exists) {
        const id = ids.current.get(board.id) ?? crypto.randomUUID()
        ids.current.set(board.id, id)
        try {
          await writeTravelResource(api.current, ownCollectionPath(board.id) + '/items/' + id, { ...reference, id }, abort.signal)
        } catch (err) {
          if (!alive()) return
          if (err instanceof TravelRequestError && err.status !== 409 && err.status < 500) throw err
          exists = await contains(api.current, username, board.id, reference, abort.signal)
          if (!exists) throw err
        }
      }
      if (!alive()) return
      if (exists) {
        setMembership(prev => ({ ...prev, [board.id]: 'present' }))
        setDuplicateBoard(board.title)
        if (create) setDraft(null)
        return
      }
      window.dispatchEvent(new CustomEvent('chatnet:travel-updated', { detail: { sessionId, scope: 'resources' } }))
      onSaved?.(t('profile.boardSavedOk'))
      onClose()
    } catch { if (alive()) setFailed(true) }
    finally { if (!abort.signal.aborted) { active.current = null; setBusy(false) } }
  }

  return <Dialog open onOpenChange={open => { if (!open && !busy) onClose() }}>
    <DialogContent portalContainer={portal} showCloseButton={!busy} className="max-h-[90dvh] overflow-y-auto">
      <DialogTitle>{t('profile.boardSaveTo')}</DialogTitle>
      <DialogDescription className="line-clamp-2 wrap-anywhere">{title}</DialogDescription>
      {draft ? <form className="grid gap-3" onSubmit={e => { e.preventDefault(); void save(draft, true) }}>
        <label className="grid gap-2 text-ui-label font-semibold">{t('profile.boardName')}
          <Input value={draft.title} required maxLength={120} disabled={busy} placeholder={t('profile.boardExample')} onChange={e => setDraft({ ...draft, title: e.target.value })} />
        </label>
        <fieldset className="grid gap-2 border-0 p-0">
          <legend className="text-ui-label font-semibold">{t('profile.boardAccess')}</legend>
          {[false, true].map(shared => {
            const Icon = shared ? Globe2 : LockKeyhole
            return <label key={String(shared)} className="flex items-center gap-3 rounded-ui-md border border-border-subtle p-3 text-ui-label">
              <Icon size={18}/><span className="flex-1">{t(shared ? 'common.public' : 'profile.passportPrivate')}</span>
              <input type="radio" name="collection-access" checked={draft.shared === shared} disabled={busy} onChange={() => setDraft({ ...draft, shared })}/>
            </label>
          })}
        </fieldset>
        <div className="flex justify-end gap-2">
          <Button type="button" variant="outline" disabled={busy} onClick={() => { setDraft(null); setFailed(false) }}>{t('common.cancel')}</Button>
          <Button type="submit" disabled={busy || !draft.title.trim()}>{t('common.save')}</Button>
        </div>
      </form> : <>
        <div className="grid gap-2">
          {boards.map(board => {
            const added = membership[board.id] === 'present'
            const checking = membership[board.id] === undefined
            return <Button key={board.id} variant="outline" size="content" className="min-h-control-touch justify-between gap-3 p-3 text-start disabled:opacity-100" disabled={busy || added || checking} onClick={() => void save(board)}>
              <span className="grid min-w-0 gap-1">
                <span className="truncate">{board.title}</span>
                <span className="flex items-center gap-1 text-ui-caption text-muted-foreground">
                  {board.shared ? <Globe2 size={14}/> : <LockKeyhole size={14}/>}
                  {t(board.shared ? 'common.public' : 'profile.passportPrivate')}
                </span>
              </span>
              {added ? <span className="flex shrink-0 items-center gap-1 text-ui-caption text-primary"><Check size={16} aria-hidden="true"/>{t('profile.boardAdded')}</span>
                : checking ? <span className="shrink-0 text-ui-caption text-muted-foreground">{t('common.loading')}</span>
                : <Plus size={18} aria-hidden="true"/>}
            </Button>
          })}
          {loading && <p role="status">{t('common.loading')}</p>}
          {!loading && !boards.length && !loadError && <p className="text-muted-foreground">{t('profile.boardNoBoards')}</p>}
          {loadError && <Button variant="outline" disabled={busy} onClick={() => { setLoading(true); setLoadError(false); setRevision(n => n + 1) }}>{t('common.retry')}</Button>}
          {cursor && !loading && <Button variant="ghost" disabled={busy} onClick={() => void more()}>{t('profile.boardMore')}</Button>}
        </div>
        <Button disabled={busy} onClick={() => { setFailed(false); setDraft({ id: crypto.randomUUID(), title: '', shared: false }) }}><Plus/>{t('profile.travelCreateCollection')}</Button>
      </>}
      {busy && <p role="status" className="text-ui-caption text-muted-foreground">{t('common.loading')}</p>}
      {duplicateBoard && <p role="status" className="text-ui-label text-primary">{t('profile.boardAdded')} · {duplicateBoard}</p>}
      {failed && <p role="alert" className="text-ui-label text-destructive">{t('profile.tripWriteFailed')}</p>}
    </DialogContent>
  </Dialog>
}
