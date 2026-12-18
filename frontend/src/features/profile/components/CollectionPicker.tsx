import { useState, type ReactNode } from 'react'
import { BookmarkPlus, Check, Circle, CircleCheck, FileText, MapPin } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogFooter, DialogTitle } from '@/shared/ui/dialog'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { ProfileRequest } from '../api/profile'
import {
  ownCollectionPath,
  writeTravelResource,
  type Collection,
  type CollectionItem,
} from '../api/travelResources'
import { useTravelMutation } from '../hooks/useTravelResources'
import { useTravelDraft } from '../hooks/useTravelDraft'
import {
  useChoiceSearch,
  refKey,
  type Choice,
  useCollectionChoices,
  type ChoiceSources,
} from '../hooks/useCollectionChoices'
import { TravelRequestError } from '../api/travelPassport'
import { CollectionCover, Filters } from './CollectionCards'
import { SavedPostsEmpty } from './TravelResources'

export function ChoiceLabel({ choice }: { choice: Choice }) {
  const t = useUiTranslation(),
    Icon = choice.placeId ? MapPin : FileText
  const title = choice.title || t('profile.travelOpenPost') + ' · ' + choice.postId
  return (
    <>
      <CollectionCover photo={choice.photo} place={!!choice.placeId} className="size-14 shrink-0 rounded-ui-md" />
      <span className="grid min-w-0 flex-1 gap-1 text-start">
        <span className="line-clamp-2 font-semibold wrap-anywhere">{title}</span>
        <span className="flex min-w-0 items-center gap-1 text-ui-caption text-muted-foreground">
          <Icon size={14} />
          <span className="truncate">
            {t(choice.placeId ? 'profile.travelPlaces' : 'feed.post')}
            {choice.subtitle ? ' · ' + choice.subtitle : ''}
          </span>
        </span>
      </span>
    </>
  )
}
type Props = {
  request: ProfileRequest
  username: string
  choices: ChoiceSources
  close: (changed?: boolean) => void
  done: () => void
}
type Mode =
  | { board: Collection; existing: CollectionItem[]; initial?: Choice }
  | { board?: undefined; saveTo: (choice: Choice) => void }
function makeItem(choice: Choice): CollectionItem {
  return { id: crypto.randomUUID(), postId: choice.postId, placeId: choice.placeId }
}
type ResultsProps = Pick<Props, 'request' | 'choices'> & {
  query: string
  filter: number
  savedOnly: boolean
  renderChoice: (choice: Choice) => ReactNode
}

function PickerResults({ request, choices, query, filter, savedOnly, renderChoice }: ResultsProps) {
  const t = useUiTranslation()
  const sources = useCollectionChoices(request, {
    query, savedOnly,
    skipPosts: !query || filter === 1,
    skipPlaces: (!query && savedOnly) || filter === 2,
  })
  const places = !query && savedOnly ? choices.places : sources.places
  const posts = query ? sources.posts : choices.posts
  const showPlaces = filter !== 2
  const showPosts = filter !== 1
  const locations = showPlaces ? places.items.filter(p => !savedOnly || p.saved) : []
  const rows = [
    ...locations.filter(p => p.saved),
    ...(showPosts ? posts.items : []),
    ...locations.filter(p => !p.saved),
  ]
  const loading = (showPlaces && places.loading) || (showPosts && posts.loading)
  const emptyPosts = showPosts && !query && !posts.error && !posts.loading && !posts.items.length
  const errors = [showPlaces && places, showPosts && posts].filter(source => source && source.error)
  return (
    <>
      {emptyPosts && <SavedPostsEmpty />}
      {rows.map(renderChoice)}
      {loading && <p role="status">{t('common.loading')}</p>}
      {!rows.length && !loading && !errors.length && !emptyPosts && <p role="status">{t('profile.travelNoResults')}</p>}
      {errors.length > 0 && (
        <div role="alert" className="grid gap-2 text-ui-label">
          {t('profile.travelUnavailable')}
          <Button variant="outline" onClick={() => {
            for (const source of errors) {
              if (source && source.cursor) void source.more()
              else if (source) source.reload()
            }
          }}>{t('common.retry')}</Button>
        </div>
      )}
      {showPosts && posts.cursor && !posts.error && (
        <Button variant="outline" disabled={posts.loading} onClick={() => void posts.more()}>
          {t('profile.loadOlderPosts')}
        </Button>
      )}
    </>
  )
}

export default function CollectionPicker(props: Props & Mode) {
  const { board, choices, close, done, request, username } = props
  const t = useUiTranslation()
  const [search, setSearch] = useState(''),
    [filter, setFilter] = useState(0)
  const mutation = useTravelMutation(done)
  const [pending, setPending, draftError] = useTravelDraft<CollectionItem[]>(
    'collection-selection:' + username + ':' + board?.id,
    !!board,
  )
  const [legacy, clearLegacy] = useTravelDraft<CollectionItem>('item:' + username + ':' + board?.id, !!board)
  const [confirmed, setConfirmed] = useState<string[]>([])
  const existing = new Set([...(board ? props.existing.map(refKey) : []), ...confirmed])
  const [initial] = useState(() => (board && props.initial ? [makeItem(props.initial)] : []))
  const selected = [
    ...(pending ?? (legacy && (legacy.placeId || legacy.postId) ? [legacy] : [])),
    ...initial.filter((x) => pending === null && !legacy),
  ].filter((i) => !existing.has(refKey(i)))
  const { query, waiting } = useChoiceSearch(search)
  function update(items: CollectionItem[]) {
    setPending(items)
    if (legacy) clearLegacy(null)
  }
  function cancel() {
    if (!mutation.busy) {
      if (board && !mutation.error) {
        setPending(null)
        clearLegacy(null)
      }
      close(confirmed.length > 0)
    }
  }

  function submit() {
    if (!board || !selected.length) return
    void mutation.run(
      async (signal) => {
        const remaining = selected.slice()
        while (remaining.length) {
          const item = remaining[0]
          try {
            await writeTravelResource(request, ownCollectionPath(board.id) + '/items/' + item.id, item, signal)
          } catch (error) {
            // A duplicate on a later collection page already satisfies this add.
            if (!(error instanceof TravelRequestError && error.status === 409)) throw error
          }
          if (signal.aborted) return
          remaining.shift()
          setConfirmed(previous => [...previous, refKey(item)])
          update(remaining)
        }
      },
      () => setPending(null),
    )
  }
  return (
    <Dialog
      open
      onOpenChange={(open) => {
        if (!open) cancel()
      }}
    >
      <DialogContent aria-describedby={undefined} className="flex max-h-[90dvh] min-h-0 flex-col gap-3 p-5">
        <DialogTitle className="pe-7">{t(board ? 'profile.boardAdd' : 'profile.boardSaved')}</DialogTitle>
        {board && <div className="truncate text-ui-label text-muted-foreground">{board.title}</div>}
        {filter !== 1 && <p className="m-0 text-ui-caption text-muted-foreground">{t('profile.boardPostSource')}</p>}
        <Filters
          picker
          search={search}
          setSearch={setSearch}
          filter={filter}
          change={setFilter}
          label={t(filter === 2 ? 'profile.travelSearchSavedPost' : filter === 1 ? 'profile.travelSearchPlace' : 'profile.boardPick')}
        />
        <div className="grid min-h-0 gap-1 overflow-y-auto overscroll-contain p-1">
          {waiting ? <p role="status">{t('common.loading')}</p> : <PickerResults
            key={query + ':' + filter}
            request={request}
            query={query}
            filter={filter}
            choices={choices}
            savedOnly={!board}
            renderChoice={(choice) => {
              const added = existing.has(choice.id),
                checked = selected.some((i) => refKey(i) === choice.id)
              return (
                <button
                  type="button"
                  key={choice.id}
                  aria-pressed={board ? checked : undefined}
                  disabled={added || mutation.busy}
                  className={
                    'flex min-w-0 cursor-pointer items-center gap-3 rounded-ui-md border-0 p-2 text-ui-label hover:bg-accent disabled:cursor-default disabled:opacity-60 ' +
                    (checked ? 'bg-accent text-primary' : 'bg-transparent text-foreground')
                  }
                  onClick={() => {
                    if (!props.board) return props.saveTo(choice)
                    update(
                      checked
                        ? selected.filter((i) => refKey(i) !== choice.id)
                        : [...selected, makeItem(choice)],
                    )
                  }}
                >
                  <ChoiceLabel choice={choice} />
                  {added ? (
                    <span className="flex items-center gap-1 text-ui-caption">
                      <Check size={14} />
                      {t('profile.boardAdded')}
                    </span>
                  ) : !board ? (
                    <BookmarkPlus className="text-primary" size={19} />
                  ) : checked ? (
                    <CircleCheck size={19} />
                  ) : (
                    <Circle className="text-muted-foreground" size={19} />
                  )}
                </button>
              )
            }}
          />}
        </div>
        {(mutation.error || draftError) && (
          <p role="alert" className="text-ui-label text-destructive">
            {t(mutation.error ? 'profile.boardPartial' : 'profile.travelSaveError')}
          </p>
        )}
        {board && (
          <DialogFooter className="border-t border-border-subtle pt-3">
            {selected.length > 0 && (
              <Button variant="ghost" className="me-auto" disabled={mutation.busy} onClick={() => update([])}>
                {t('profile.boardClearSelection')}
              </Button>
            )}
            <Button variant="outline" disabled={mutation.busy} onClick={cancel}>
              {t('common.cancel')}
            </Button>
            <Button disabled={!selected.length || mutation.busy} onClick={submit}>
              {selected.length
                ? t('profile.boardSelected', { count: selected.length })
                : t('profile.boardAdd')}
            </Button>
          </DialogFooter>
        )}
      </DialogContent>
    </Dialog>
  )
}
