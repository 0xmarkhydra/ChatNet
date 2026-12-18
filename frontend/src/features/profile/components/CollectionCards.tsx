import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Bookmark, Ellipsis, FileText, Globe2, LockKeyhole, MapPin, Minus } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { SearchField } from '@/shared/ui/search-field'
import { useUiTranslation } from '@/shared/i18n/locale'
import { placeUrl } from '@/shared/api/places'
import { feedPostPath } from '@/shared/utils/feedPostPath'
import type { ProfileRequest } from '../api/profile'
import { readCollectionItems, type Collection, type CollectionItem } from '../api/travelResources'
import { useTravelResources } from '../hooks/useTravelResources'
import { refKey, useCollectionPreviews, type Choice } from '../hooks/useCollectionChoices'

export function CollectionCover({ photo, place, className }: { photo?: string; place: boolean; className: string }) {
  const [failed, setFailed] = useState<string>()
  const Icon = place ? MapPin : FileText
  if (photo && photo !== failed) {
    return <img alt="" loading="lazy" className={className + ' object-cover'} src={photo} onError={() => setFailed(photo)} />
  }
  return (
    <span aria-hidden="true" className={className + ' grid place-items-center bg-linear-to-br from-accent to-muted text-primary/70'}>
      <Icon size={26} />
    </span>
  )
}

export function Visibility({ shared }: { shared: boolean }) {
  const t = useUiTranslation(),
    Icon = shared ? Globe2 : LockKeyhole
  return (
    <span className="inline-flex items-center gap-1.5 rounded-ui-sm bg-card/95 px-2 py-1 text-ui-caption font-semibold text-foreground shadow-ui-sm">
      <Icon size={14} />
      {t(shared ? 'common.public' : 'profile.passportPrivate')}
    </span>
  )
}
export function Counts({ items, more }: { items: CollectionItem[]; more: boolean }) {
  const t = useUiTranslation()
  const places = items.filter((i) => i.placeId).length
  return (
    <span className="flex flex-wrap items-center gap-2 text-ui-caption font-normal text-muted-foreground">
      <span className="flex items-center gap-1">
        <MapPin size={15} />
        {t('profile.boardPlaceCount', { count: places })}
      </span>
      ·
      <span className="flex items-center gap-1">
        <FileText size={15} />
        {t('common.countPosts', { count: items.length - places })}
      </span>
      {more && <small>{t('profile.boardVisible')}</small>}
    </span>
  )
}
export function Filters({
  boards = false,
  picker = false,
  hide = false,
  filter,
  change,
  search,
  setSearch,
  label,
}: {
  boards?: boolean
  picker?: boolean
  hide?: boolean
  filter: number
  change: (n: number) => void
  search: string
  setSearch: (s: string) => void
  label: string
}) {
  const t = useUiTranslation()
  const labels = boards
    ? [t('common.all'), t('profile.passportPrivate'), t('common.public')]
    : [t('common.all'), t('profile.travelPlaces'), t(picker ? 'profile.travelSavedPosts' : 'feed.post')]
  return (
    <div className="flex min-w-0 flex-col-reverse justify-between gap-3 @2xl:flex-row @2xl:items-center">
      {!hide && (
        <div className="flex min-w-0 flex-wrap gap-1">
          {labels.map((name, i) => {
            const Icon = boards ? [null, LockKeyhole, Globe2][i] : [null, MapPin, FileText][i]
            return (
              <Button
                key={name}
                type="button"
                aria-pressed={i === filter}
                variant="ghost"
                className={
                  'min-h-10 gap-1 px-2 text-ui-label @2xl:px-3 ' +
                  (filter === i ? 'bg-accent text-primary' : 'text-muted-foreground')
                }
                onClick={() => change(i)}
              >
                {Icon && <Icon size={16} />}
                {name}
              </Button>
            )
          })}
        </div>
      )}
      <SearchField
        className="bg-card @2xl:max-w-72"
        maxLength={picker ? 100 : undefined}
        value={search}
        onValueChange={setSearch}
        aria-label={label}
        placeholder={label}
      />
    </div>
  )
}
type BoardProps = {
  request: ProfileRequest
  username: string
  board: Collection
  offlineKey?: string
  catalog: Map<string, Choice>
  open: () => void
  edit?: () => void
}
export function CollectionCard({ request, username, board, offlineKey, catalog, open, edit }: BoardProps) {
  const t = useUiTranslation()
  const data = useTravelResources(
    (signal, after) => readCollectionItems(request, username, board.id, signal, after),
    offlineKey,
  )
  const preview = data.items.slice(0, 3)
  const previews = useCollectionPreviews(request, preview, catalog, !data.offline && !data.error)
  return (
    <article className="relative min-w-0 rounded-ui-xl border border-border-subtle bg-card p-2 shadow-ui-sm transition-shadow hover:border-primary/40">
      <button
        type="button"
        onClick={open}
        className="block w-full min-w-0 cursor-pointer rounded-ui-lg border-0 bg-transparent p-0 text-start text-foreground focus-visible:outline-2 focus-visible:outline-ring"
      >
        <span
          className={
            'relative grid aspect-[1.75] gap-1 overflow-hidden rounded-ui-lg bg-linear-to-br from-accent to-muted ' +
            (preview.length > 1 ? 'grid-cols-[1.8fr_1fr] grid-rows-2' : 'place-items-center')
          }
        >
          {preview.map((item, i) => {
            const choice = previews.get(refKey(item))
            return (
              <CollectionCover
                key={item.id}
                place={!!item.placeId}
                photo={choice?.photo}
                className={
                  'size-full min-h-0 min-w-0 ' +
                  (preview.length > 1 && (!i || preview.length === 2) ? 'row-span-2' : '')
                }
              />
            )
          })}
          {!preview.length && <Bookmark size={36} className="text-primary/60" />}
          <span className="absolute start-2.5 top-2.5">
            <Visibility shared={board.shared} />
          </span>
        </span>
        <span className="grid min-w-0 gap-1.5 ps-2 pe-10 pt-3 pb-2">
          <strong className="truncate text-ui-section">{board.title}</strong>
          {data.error || data.loading ? (
            <span className="text-ui-caption text-muted-foreground">
              {t(data.error ? 'profile.travelUnavailable' : 'common.loading')}
            </span>
          ) : (
            <Counts items={data.items} more={!!data.cursor} />
          )}
        </span>
      </button>
      {edit && (
        <Button
          type="button"
          aria-label={t('common.edit') + ' ' + board.title}
          className="absolute end-2 bottom-8 text-muted-foreground"
          variant="ghost"
          size="icon"
          onClick={edit}
        >
          <Ellipsis />
        </Button>
      )}
    </article>
  )
}
export function ItemCard({
  item,
  choice,
  remove,
}: {
  item: CollectionItem
  choice?: Choice
  remove?: () => void
}) {
  const t = useUiTranslation(),
    Icon = item.placeId ? MapPin : FileText
  const title =
    choice?.title || item.placeName || item.placeId || t('profile.travelOpenPost') + ' · ' + item.postId
  return (
    <article className="relative min-w-0 overflow-hidden rounded-ui-xl border border-border-subtle bg-card">
      <Link
        className="group block text-foreground no-underline"
        to={item.placeId ? placeUrl(item.placeId) : feedPostPath(item.postId!)}
      >
        <CollectionCover place={!!item.placeId} photo={choice?.photo} className="aspect-[2.1] w-full" />
        <div className="grid gap-2 p-4">
          <span className="flex items-center gap-1.5 text-ui-caption text-primary">
            <Icon size={16} />
            {t(item.placeId ? 'profile.travelPlaces' : 'feed.post')}
          </span>
          <strong className="line-clamp-3 text-ui-body wrap-anywhere group-hover:text-primary">
            {title}
          </strong>
          {choice?.subtitle && (
            <span className="line-clamp-2 text-ui-label text-muted-foreground wrap-anywhere">
              {choice.subtitle}
            </span>
          )}
        </div>
      </Link>
      {remove && (
        <Button
          aria-label={t('profile.boardRemove') + ' ' + title}
          variant="secondary"
          size="icon"
          className="absolute end-3 top-3 rounded-full bg-card shadow-ui-sm"
          onClick={remove}
        >
          <Minus />
        </Button>
      )}
    </article>
  )
}
