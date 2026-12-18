import { useState } from 'react'
import { BookmarkPlus, Check, Circle, CircleCheck, FileText, MapPin } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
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
  coverFor,
  normalize,
  refKey,
  type Choice,
  type useCollectionChoices,
} from '../hooks/useCollectionChoices'
import { Filters } from './CollectionCards'

export function ChoiceLabel({ choice }: { choice: Choice }) {
  const t = useUiTranslation(),
    Icon = choice.placeId ? MapPin : FileText
  const title = choice.title || t('profile.travelOpenPost') + ' · ' + choice.postId
  return (
    <>
      <img
        className="size-14 shrink-0 rounded-ui-md object-cover"
        alt=""
        src={choice.photo || coverFor(choice, title)}
      />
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
  choices: ReturnType<typeof useCollectionChoices>
  close: () => void
  done: () => void
}
type Mode =
  | { board: Collection; existing: CollectionItem[]; initial?: Choice }
  | { board?: undefined; saveTo: (choice: Choice) => void }
function makeItem(choice: Choice): CollectionItem {
  return { id: crypto.randomUUID(), postId: choice.postId, placeId: choice.placeId }
}
export default function CollectionPicker(props: Props & Mode) {
  const { board, choices, close, done, request, username } = props
  const t = useUiTranslation(),
    locale = useUiLocale()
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
  const rows = choices.items.filter(
    (item) =>
      (board || item.saved) &&
      (!filter || (item.placeId ? 1 : 2) === filter) &&
      normalize(item.title + ' ' + item.subtitle).includes(normalize(search)),
  )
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
      close()
    }
  }

  function submit() {
    if (!board || !selected.length) return
    void mutation.run(
      async (signal) => {
        const remaining = selected.slice()
        while (remaining.length) {
          const item = remaining[0]
          await writeTravelResource(request, ownCollectionPath(board.id) + '/items/' + item.id, item, signal)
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
        <Filters
          search={search}
          setSearch={setSearch}
          filter={filter}
          change={setFilter}
          label={t('profile.boardPick')}
        />
        <div className="grid min-h-0 gap-1 overflow-y-auto overscroll-contain p-1">
          {choices.error ? (
            <Button variant="outline" onClick={choices.reload}>
              {t('common.retry')}
            </Button>
          ) : (
            !rows.length && (
              <p role="status">{t(choices.loading ? 'common.loading' : 'profile.travelNoResults')}</p>
            )
          )}
          {rows.map((choice) => {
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
          })}
        </div>
        {(mutation.error || draftError) && (
          <p role="alert" className="text-ui-label text-destructive">
            {t(mutation.error ? 'profile.boardPartial' : 'profile.travelSaveError')}
          </p>
        )}
        {board && (
          <footer className="flex justify-end gap-2 border-t border-border-subtle pt-3">
            <Button variant="outline" disabled={mutation.busy} onClick={cancel}>
              {t('common.cancel')}
            </Button>
            <Button disabled={!selected.length || mutation.busy} onClick={submit}>
              {selected.length
                ? t('profile.boardSelected', { count: formatUiNumber(selected.length, locale) })
                : t('profile.boardAdd')}
            </Button>
          </footer>
        )}
      </DialogContent>
    </Dialog>
  )
}
