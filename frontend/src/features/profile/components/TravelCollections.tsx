import { useState } from 'react'
import {
  ArrowLeft,
  Bookmark,
  BookmarkPlus,
  ChevronRight,
  Globe2,
  LockKeyhole,
  Pencil,
  Plus,
} from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogTitle } from '@/shared/ui/dialog'
import { Input } from '@/shared/ui/input'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ProfileRequest } from '../api/profile'
import {
  ownCollectionPath,
  readCollectionItems,
  readCollections,
  writeTravelResource,
  type Collection,
  type CollectionItem,
} from '../api/travelResources'
import {
  useTravelResources,
  useTravelMutation,
  travelOfflinePrefix,
  clearTravelOffline,
} from '../hooks/useTravelResources'
import { useTravelDraft } from '../hooks/useTravelDraft'
import { normalize, refKey, useCollectionChoices, useCollectionPreviews, type Choice } from '../hooks/useCollectionChoices'
import { PageState, SavedPostsEmpty } from './TravelResources'
import { CollectionCard, Counts, Filters, ItemCard, Visibility } from './CollectionCards'
import CollectionPicker, { ChoiceLabel } from './CollectionPicker'

type Props = { request: ProfileRequest; username: string; readOnly?: boolean }
const grid = 'grid min-w-0 gap-4 @xl:grid-cols-2 @4xl:grid-cols-3'
const titleStyle = 'm-0 text-ui-display font-bold tracking-tight wrap-anywhere'
type Removal = { board: Collection; item?: CollectionItem }

function Empty({ filtered, action, label }: { filtered: boolean; action?: () => void; label: string }) {
  const t = useUiTranslation()
  return (
    <div className="col-span-full grid justify-items-center gap-3 rounded-ui-xl border border-dashed border-border bg-card py-8">
      <Bookmark className="text-primary" />
      <strong>{filtered ? t('profile.travelNoResults') : label}</strong>
      {!filtered && action && (
        <Button variant="outline" onClick={action}>
          <Plus />
          {t('profile.boardAdd')}
        </Button>
      )}
    </div>
  )
}
type Common = Props & {
  choices: ReturnType<typeof useCollectionChoices>
  catalog: Map<string, Choice>
  offline?: string
  edit: (board: Collection) => void
  back: () => void
}
function Detail({
  request,
  username,
  board,
  readOnly,
  choices,
  catalog,
  offline,
  edit,
  back,
  initial,
  autoAdd,
  remove,
}: Common & {
  board: Collection
  initial?: Choice
  autoAdd: boolean
  remove: (item: CollectionItem) => void
}) {
  const t = useUiTranslation()
  const data = useTravelResources(
    (signal, after) => readCollectionItems(request, username, board.id, signal, after),
    offline,
  )
  const [search, setSearch] = useState(''),
    [filter, setFilter] = useState(0)
  const [picker, setPicker] = useState(autoAdd),
    [first, setFirst] = useState(initial)
  const [saved, setSaved] = useState(false)
  const previews = useCollectionPreviews(request, data.items, catalog, !data.offline && !data.error)
  function close() {
    setPicker(false)
    setFirst(undefined)
  }
  const rows = data.items.filter((item) => {
    const choice = previews.get(refKey(item))
    return (
      (!filter || (item.placeId ? 1 : 2) === filter) &&
      normalize([item.placeName, choice?.title, choice?.subtitle, item.postId].join(' ')).includes(
        normalize(search),
      )
    )
  })
  const open = () => {
    setPicker(true)
    setSaved(false)
  }
  return (
    <>
      <button
        className="flex w-fit cursor-pointer items-center gap-2 border-0 bg-transparent p-0 text-ui-label font-semibold text-primary hover:underline"
        onClick={back}
      >
        <ArrowLeft size={18} />
        {t('profile.boardBack')}
      </button>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="grid min-w-0 gap-2">
          <h2 className={titleStyle}>{board.title}</h2>
          <div className="flex flex-wrap items-center gap-3">
            <Visibility shared={board.shared} />
            {!data.error && <Counts items={data.items} more={!!data.cursor} />}
          </div>
        </div>
        {!readOnly && (
          <div className="flex flex-wrap gap-2">
            <Button variant="outline" onClick={() => edit(board)}>
              <Pencil />
              {t('common.edit')}
            </Button>
            <Button onClick={open} disabled={data.error || data.loading || data.offline}>
              <Plus />
              {t('profile.boardAdd')}
            </Button>
          </div>
        )}
      </div>
      {saved && (
        <span className="text-ui-label text-primary" role="status">
          {t('profile.boardSavedOk')}
        </span>
      )}
      <Filters
        search={search}
        setSearch={setSearch}
        filter={filter}
        change={setFilter}
        label={t('profile.boardInside')}
      />
      <div className={grid}>
        {rows.map((item) => (
          <ItemCard
            key={item.id}
            item={item}
            choice={previews.get(refKey(item))}
            remove={readOnly ? undefined : () => remove(item)}
          />
        ))}
        {!data.loading && !data.error && !rows.length && (
          <Empty
            filtered={!!filter || !!search}
            label={t('profile.boardEmpty')}
            action={readOnly || data.offline ? undefined : open}
          />
        )}
      </div>
      {(data.error || data.loading || data.cursor || data.offline) && <PageState data={data} />}
      {picker && !readOnly && !data.error && !data.offline && (!data.loading || data.items.length > 0) && (
        <CollectionPicker
          request={request}
          username={username}
          board={board}
          existing={data.items}
          initial={first}
          choices={choices}
          close={(changed) => {
            close()
            if (changed) data.reload()
          }}
          done={() => {
            close()
            setFilter(0)
            setSearch('')
            setSaved(true)
            data.reload()
          }}
        />
      )}
    </>
  )
}
export default function TravelCollections({ request, username, readOnly = false }: Props) {
  return <CollectionLibrary key={JSON.stringify([username, readOnly])} request={request} username={username} readOnly={readOnly} />
}

function CollectionLibrary({ request, username, readOnly = false }: Props) {
  const t = useUiTranslation()
  const prefix = travelOfflinePrefix(username)
  const [offline, setOffline] = useState(() => {
    try {
      return !readOnly && localStorage.getItem(prefix + 'enabled') === '1'
    } catch {
      return false
    }
  })
  const data = useTravelResources(
    (signal, after) => readCollections(request, username, signal, after),
    offline ? prefix + 'collections' : undefined,
  )
  const choices = useCollectionChoices(request, { savedOnly: true, skipPlaces: readOnly, skipPosts: readOnly })
  const { places, posts } = choices
  const saved = [...places.items.filter(item => item.saved), ...posts.items]
  const catalog = new Map(saved.map((v) => [v.id, v]))
  const [draft, setDraft, draftError] = useTravelDraft<Collection>('collection:' + username, !readOnly)
  const [active, setActive] = useState<Collection>()
  const [search, setSearch] = useState(''),
    [filter, setFilter] = useState(0)
  const [limit, setLimit] = useState(6)
  const [remove, setRemove] = useState<Removal>()
  const [revision, setRevision] = useState(0)
  const [quick, setQuick] = useState<Choice>(),
    [all, setAll] = useState(false)
  const [start, setStart] = useState<{ choice?: Choice }>()
  const [failed, setFailed] = useState(false)
  const mutation = useTravelMutation(data.reload)
  const boards = data.items.filter((b) => !readOnly || b.shared)
  const board = boards.find((b) => b.id === active?.id) ?? ((data.loading || data.cursor) && !data.error ? active : undefined)
  const results = boards.filter(
    (b) => (!filter || Number(b.shared) === filter - 1) && normalize(b.title).includes(normalize(search)),
  )
  const editing = draft && boards.some((b) => b.id === draft.id)
  function edit(b?: Collection) {
    setFailed(false)
    setDraft(b ?? { id: crypto.randomUUID(), title: '', shared: false })
  }
  function enter(b: Collection, add = false) {
    setActive(b)
    setStart(add ? { choice: quick } : undefined)
    setQuick(undefined)
    setAll(false)
  }
  function back() {
    setActive(undefined)
    setStart(undefined)
    setSearch('')
    setFilter(0)
  }
  function save() {
    if (!draft?.title.trim()) return
    const updated = { ...draft, title: draft.title.trim() }
    setFailed(true)
    void mutation.run(
      (signal) => writeTravelResource(request, ownCollectionPath(updated.id), updated, signal),
      () => {
        setDraft(null)
        if (!editing) enter(updated, true)
        else if (active) setActive(updated)
        else {
          setSearch('')
          setFilter(0)
        }
      },
    )
  }
  function confirmRemoval() {
    if (!remove) return
    const { board, item } = remove
    setFailed(true)
    void mutation.run(
      (signal) =>
        writeTravelResource(
          request,
          ownCollectionPath(board.id) + (item ? '/items/' + encodeURIComponent(item.id) : ''),
          null,
          signal,
        ),
      () => {
        setRemove(undefined)
        setDraft(null)
        if (item) setRevision((n) => n + 1)
        else back()
      },
    )
  }
  function choose(c: Choice) {
    setAll(false)
    setQuick(c)
  }
  const error = ((failed && mutation.error) || draftError) && (
    <p className="text-ui-label text-destructive" role="alert">
      {t('profile.tripWriteFailed')}
    </p>
  )
  return (
    <section className="@container min-w-0 text-foreground">
      <div className="grid min-w-0 gap-5">
        {board ? (
          <Detail
            key={board.id + ':' + revision}
            board={board}
            request={request}
            username={username}
            readOnly={readOnly}
            catalog={catalog}
            choices={choices}
            offline={offline ? prefix + 'items:' + board.id : undefined}
            edit={edit}
            back={back}
            autoAdd={!!start}
            initial={start?.choice}
            remove={(item) => {
              setFailed(false)
              setStart(undefined)
              setRemove({ board, item })
            }}
          />
        ) : (
          <>
            <header className="flex flex-wrap items-center justify-between gap-3">
              <div className="min-w-0">
                <h2 className={titleStyle}>{t('profile.travelCollections')}</h2>
                {!readOnly && (
                  <p className="mt-1 mb-0 text-ui-body text-muted-foreground">{t('profile.boardHint')}</p>
                )}
              </div>
              {!readOnly && (
                <Button size="lg" onClick={() => edit()}>
                  <Plus />
                  {t('profile.travelCreateCollection')}
                </Button>
              )}
            </header>
            <Filters
              boards
              hide={readOnly}
              filter={filter}
              change={setFilter}
              search={search}
              setSearch={setSearch}
              label={t('profile.boardSearch')}
            />
            <div className={grid}>
              {results.slice(0, limit).map((b) => (
                <CollectionCard
                  key={b.id}
                  board={b}
                  request={request}
                  username={username}
                  offlineKey={offline ? prefix + 'items:' + b.id : undefined}
                  catalog={catalog}
                  open={() => enter(b)}
                  edit={!readOnly ? () => edit(b) : undefined}
                />
              ))}
              {!results.length && !data.error && !data.loading && (
                <Empty filtered={!!filter || !!search} label={t('profile.boardNoBoards')} />
              )}
            </div>
            {results.length > limit && (
              <Button variant="outline" onClick={() => setLimit((n) => n + 6)}>
                {t('profile.boardMore')}
              </Button>
            )}
            {(data.loading || data.error || data.offline || data.cursor) && <PageState data={data} />}
            {!readOnly && (
              <>
                <div className="mt-2 flex flex-wrap items-center justify-between gap-2 border-t border-border-subtle pt-5">
                  <div>
                    <h3 className="m-0 text-ui-section font-bold">{t('profile.boardSaved')}</h3>
                    <p className="mt-1 mb-0 text-ui-label text-muted-foreground">
                      {t('profile.boardSavedHint')}
                    </p>
                  </div>
                  {saved.length > 3 && (
                    <Button variant="ghost" className="text-primary" onClick={() => setAll(true)}>
                      {t('profile.travelViewAll')}
                      <ChevronRight />
                    </Button>
                  )}
                </div>
                <div className={grid}>
                  {saved.slice(0, 3).map((c) => (
                    <button
                      type="button"
                      key={c.id}
                      className="flex min-w-0 cursor-pointer items-center gap-3 rounded-ui-lg border border-border-subtle bg-card p-3 text-foreground hover:border-primary/40"
                      onClick={() => choose(c)}
                    >
                      <ChoiceLabel choice={c} />
                      <span className="grid size-9 shrink-0 place-items-center rounded-full bg-accent text-primary">
                        <BookmarkPlus size={18} />
                      </span>
                    </button>
                  ))}
                </div>
                {(posts.error || places.error) && (
                  <div role="alert" className="flex flex-wrap items-center gap-2 text-ui-label">
                    {t('profile.travelUnavailable')}
                    <Button variant="outline" onClick={() => {
                      if (places.error) places.reload()
                      if (posts.error) posts.reload()
                    }}>
                      {t('common.retry')}
                    </Button>
                  </div>
                )}
                {!saved.length && (posts.loading || places.loading) && <span role="status">{t('common.loading')}</span>}
                {!posts.loading && !posts.error && !posts.items.length && <SavedPostsEmpty />}
                <label className="flex items-center gap-2 text-ui-caption text-muted-foreground">
                  <input
                    type="checkbox"
                    checked={offline}
                    onChange={(e) => {
                      const enabled = e.target.checked
                      try {
                        if (enabled) localStorage.setItem(prefix + 'enabled', '1')
                        else clearTravelOffline(username)
                        setOffline(enabled)
                      } catch {
                        setOffline(false)
                      }
                    }}
                  />
                  {t('profile.travelOffline')}
                </label>
              </>
            )}
          </>
        )}
      </div>
      {!readOnly && (
        <>
          {all && (
            <CollectionPicker
              request={request}
              username={username}
              choices={choices}
              close={() => setAll(false)}
              done={() => setAll(false)}
              saveTo={choose}
            />
          )}
          {quick && !draft && (
            <Dialog
              open
              onOpenChange={(open) => {
                if (!open) setQuick(undefined)
              }}
            >
              <DialogContent className="max-h-[90dvh] overflow-y-auto wrap-anywhere">
                <DialogTitle>{t('profile.boardSaveTo')}</DialogTitle>
                <DialogDescription>{quick.title || t('profile.travelOpenPost')}</DialogDescription>
                {boards.map((b) => (
                  <Button
                    key={b.id}
                    variant="outline"
                    className="h-auto justify-between gap-2 p-3"
                    onClick={() => enter(b, true)}
                  >
                    <span className="truncate">{b.title}</span>
                    <Visibility shared={b.shared} />
                  </Button>
                ))}
                {data.cursor && (
                  <Button variant="ghost" disabled={data.loading} onClick={() => void data.more()}>
                    {t('profile.boardMore')}
                  </Button>
                )}
                <Button onClick={() => edit()}>
                  <Plus />
                  {t('profile.travelCreateCollection')}
                </Button>
              </DialogContent>
            </Dialog>
          )}
          {draft && !remove && (
            <Dialog
              open
              onOpenChange={(open) => {
                if (!open && !mutation.busy) setDraft(null)
              }}
            >
              <DialogContent aria-describedby={undefined} className="max-h-[90dvh] overflow-y-auto">
                <DialogTitle>
                  {t(editing ? 'profile.boardEdit' : 'profile.travelCreateCollection')}
                </DialogTitle>
                <form
                  className="grid gap-4"
                  onSubmit={(e) => {
                    e.preventDefault()
                    save()
                  }}
                >
                  <label className="grid gap-2 text-ui-label font-semibold">
                    {t('profile.boardName')}
                    <Input
                      required
                      maxLength={120}
                      disabled={mutation.busy}
                      value={draft.title}
                      placeholder={t('profile.boardExample')}
                      onChange={(e) => setDraft({ ...draft, title: e.target.value })}
                    />
                  </label>
                  <fieldset className="grid min-w-0 gap-1 border-0 p-0">
                    <legend className="mb-2 text-ui-label font-semibold">{t('profile.boardAccess')}</legend>
                    {[false, true].map((shared) => {
                      const Icon = shared ? Globe2 : LockKeyhole
                      return (
                        <label
                          key={String(shared)}
                          className={
                            'flex cursor-pointer items-center gap-3 rounded-ui-md p-3 ' +
                            (draft.shared === shared ? 'bg-accent text-primary' : '')
                          }
                        >
                          <Icon size={20} className="shrink-0" />
                          <span className="grid flex-1 gap-1 text-ui-label font-semibold">
                            {t(shared ? 'common.public' : 'profile.passportPrivate')}
                            <small className="text-ui-caption font-normal text-muted-foreground">
                              {t(shared ? 'profile.boardPublic' : 'profile.boardPrivate')}
                            </small>
                          </span>
                          <input
                            type="radio"
                            name="visibility"
                            checked={draft.shared === shared}
                            disabled={mutation.busy}
                            onChange={() => setDraft({ ...draft, shared })}
                          />
                        </label>
                      )
                    })}
                  </fieldset>
                  {error}
                  <DialogFooter>
                    {editing && (
                      <Button
                        type="button"
                        disabled={mutation.busy}
                        variant="ghost"
                        className="me-auto text-destructive"
                        onClick={() => {
                          setFailed(false)
                          setRemove({ board: draft })
                        }}
                      >
                        {t('profile.boardDelete')}
                      </Button>
                    )}
                    <Button
                      type="button"
                      variant="outline"
                      disabled={mutation.busy}
                      onClick={() => setDraft(null)}
                    >
                      {t('common.cancel')}
                    </Button>
                    <Button type="submit" disabled={mutation.busy || !draft.title.trim()}>
                      {t(editing ? 'common.save' : 'profile.boardCreateNew')}
                    </Button>
                  </DialogFooter>
                </form>
              </DialogContent>
            </Dialog>
          )}
          {remove && (
            <Dialog
              open
              onOpenChange={(open) => {
                if (!open && !mutation.busy) setRemove(undefined)
              }}
            >
              <DialogContent>
                <DialogTitle className="pe-6 wrap-anywhere">
                  {t(remove.item ? 'profile.boardRemove' : 'profile.boardDelete')} · {remove.board.title}
                </DialogTitle>
                <DialogDescription>
                  {t(remove.item ? 'profile.boardRemoveHint' : 'profile.boardDeleteHint')}
                </DialogDescription>
                {error}
                <div className="flex justify-end gap-2">
                  <Button variant="outline" disabled={mutation.busy} onClick={() => setRemove(undefined)}>
                    {t('common.cancel')}
                  </Button>
                  <Button variant="destructive" disabled={mutation.busy} onClick={confirmRemoval}>
                    {t('common.confirm')}
                  </Button>
                </div>
              </DialogContent>
            </Dialog>
          )}
        </>
      )}
    </section>
  )
}
