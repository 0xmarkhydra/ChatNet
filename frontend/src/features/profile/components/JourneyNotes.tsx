import JourneySlide from './JourneySlide'
import { useEffect, useRef, useState } from 'react'
import { CalendarDays, ChevronRight, NotebookPen, Pencil, SquarePen, Trash2 } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { SearchField } from '@/shared/ui/search-field'
import { useUiTranslation, useUiLocale, formatUiDate } from '@/shared/i18n/locale'
import { TravelRequestError } from '../api/travelPassport'
import type { ProfileRequest } from '../api/profile'
import {
  uploadJournalPhotos,
  notePath,
  readNotes,
  writeTravelResource,
  type JournalNote,
} from '../api/travelResources'
import { useTravelDraft } from '../hooks/useTravelDraft'
import { useTravelResources, useTravelMutation } from '../hooks/useTravelResources'
import { readTravelCache, useTravelCacheKey, writeTravelCache } from '../hooks/travelQueryCache'
import { JournalFiles, JournalGallery, JournalLocation } from './JournalAttachments'
import { attachmentRequestBody, type MediaAttachment } from '@/shared/utils/media'
import { useDeviceJournalPhotos } from '../hooks/useDeviceJournalPhotos'
import { PageState } from './TravelResources'

import sunrise from '@/shared/assets/travel/sun.webp'
import hills from '@/shared/assets/travel/p4.webp'
import lanterns from '@/shared/assets/travel/street.webp'
import lake from '@/shared/assets/travel/p0.webp'
import bay from '@/shared/assets/travel/p1.webp'
import bike from '@/shared/assets/travel/bike.webp'

type Draft = JournalNote & { title?: string; place?: string }

// Keep the journal readable by clients that only know the plain-text note field.
function unpack(entry: JournalNote): Draft {
  const onlyPlace = /^\u{1f4cd} ([^\n]+\[map:[^\n]+\])\n\n([\s\S]+)$/u.exec(entry.note)
  if (onlyPlace) return { ...entry, place: onlyPlace[1], note: onlyPlace[2] }
  const match = /^# ([^\n]+)\n(?:\u{1f4cd} ([^\n]+)\n)?\n([\s\S]+)$/u.exec(entry.note)
  return match ? { ...entry, title: match[1], place: match[2] ?? '', note: match[3] } : entry
}
function pack(draft: Draft) {
  const title = draft.title?.trim()
  const place = draft.place?.trim()
  return title
    ? '# ' + title + '\n' + (place ? '\u{1f4cd} ' + place + '\n' : '') + '\n' + draft.note
    : place
      ? '\u{1f4cd} ' + place + '\n\n' + draft.note
      : draft.note
}
function illustration(entry: Draft) {
  const text = pack(entry)
  if (/\u0111\u00e0 l\u1ea1t|dalat|sunrise/i.test(text)) return sunrise
  if (/h\u1ed9i an|hoi an|lantern/i.test(text)) return lanterns
  if (/hanoi|h\u00e0 n\u1ed9i/i.test(text)) return lake
  const covers = [sunrise, lanterns, lake, hills, bay]
  return covers[entry.id.charCodeAt(0) % covers.length] ?? hills
}
function JournalPhoto({ src, compact = false }: { src: string; compact?: boolean }) {
  return (
    <div aria-hidden="true" className={compact ? 'relative my-2' : 'relative my-6'}>
      <img
        alt=""
        src={src}
        className={
          'block w-full -rotate-1 border-7 border-solid border-white object-cover shadow-md ' +
          (compact ? 'h-40' : 'aspect-[2.15]')
        }
      />
      <span className="absolute -top-2 left-1/2 h-6 w-1/5 -translate-x-1/2 -rotate-5 bg-amber-200/60" />
      <img
        alt=""
        src={bike}
        className="absolute right-1 -bottom-2 aspect-[1.25] w-[24%] max-w-48 rotate-7 border-6 border-solid border-white object-cover shadow-lg"
      />
    </div>
  )
}
const paper =
  'min-w-0 overflow-hidden rounded-ui-xl border border-solid border-border-subtle bg-amber-50/70 bg-[repeating-linear-gradient(transparent_0_31px,var(--color-border-subtle)_31px_32px)] p-4 @min-[760px]:p-7 dark:bg-card'
const handwriting = 'font-[family-name:Segoe_Print,Georgia,serif] italic wrap-anywhere'
const field = 'grid gap-1 text-ui-label font-medium'
const input =
  'min-h-control-touch w-full min-w-0 rounded-ui-md border border-border bg-card px-3 py-2 text-foreground'
export default function JourneyNotes({
  username,
  request,
  showcase = false,
  compact = false,
  onShow,
  onCount,
  initialId,
  readOnly = false,
}: {
  username: string
  request: ProfileRequest
  showcase?: boolean
  compact?: boolean
  initialId?: string
  onShow?: (id?: string) => void
  onCount?: (count: number | null) => void
  readOnly?: boolean
}) {
  const t = useUiTranslation(),
    locale = useUiLocale()
  const supportKey = useTravelCacheKey(username, readOnly ? undefined : 'journal-photo-support')
  const [support, setSupport] = useState<boolean | undefined>(() => readTravelCache<boolean>(supportKey))
  const device = useDeviceJournalPhotos(username, readOnly)
  const [files, setFiles] = useState<File[]>([])
  const [loaded, setLoaded] = useState<Set<File>>(() => new Set())
  const uploads = useRef(new WeakMap<File, MediaAttachment>())
  function resetFiles() {
    setFiles([])
    setLoaded(new Set())
  }
  const data = useTravelResources(
    (signal, after) => readNotes(request, username, signal, after, value => { if (!signal.aborted) { setSupport(value); writeTravelCache(supportKey, value) } }),
    undefined,
    'journal',
    readOnly ? undefined : { username, key: 'journal-notes' },
  )
  const completeCount = !data.error && !data.offline && data.cursor === null ? data.items.length : null
  useEffect(() => { onCount?.(completeCount) }, [completeCount, onCount])
  const mutation = useTravelMutation(data.reload)
  const [draft, setDraft, draftError] = useTravelDraft<Draft>('note:' + username, !readOnly && !compact)
  const [conflict, setConflict] = useState(false)
  const [selectedId, setSelectedId] = useState<string | null>(initialId ?? null)
  const [query, setQuery] = useState('')
  const [remove, setRemove] = useState<{ id: string; version: string } | null>(null)
  const start = () => {
    setRemove(null)
    setConflict(false)
    setDraft({
      id: crypto.randomUUID(),
      day: new Date(Date.now() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 10),
      note: '',
      shared: false,
      updatedAt: 'new',
    })
  }
  const entries = [...data.items]
    .filter((n) => !readOnly || n.shared)
    .map((entry) => ({
      ...entry,
      photos: [...(entry.photos ?? []), ...(!entry.shared ? (device.photos?.get(entry.id) ?? []) : [])],
    }))
    .sort((a, b) => b.day.localeCompare(a.day))
  const filtered = entries.filter(
    (n) => !query.trim() || n.note.toLocaleLowerCase(locale).includes(query.trim().toLocaleLowerCase(locale)),
  )
  const selected = filtered.find((n) => n.id === selectedId) ?? filtered[0]
  const page = selected && unpack(selected)
  const firstLine = page?.note.split('\n')[0] ?? ''
  const useFirstLine = !page?.title && firstLine.length <= 90
  const heading = page?.title || (useFirstLine ? firstLine : t('profile.travelJournal'))
  async function writeNote(id: string, version: string, value: unknown | null, signal: AbortSignal) {
    try {
      await writeTravelResource(request, notePath(id, version), value, signal)
    } catch (err) {
      if (err instanceof TravelRequestError && err.status === 409 && !signal.aborted) {
        setConflict(true)
        setRemove(null)
        data.reload()
      }
      throw err
    }
  }
  const existing = entries.find((entry) => entry.id === draft?.id)?.photos ?? []
  const kept = (draft?.photos ?? []).map(
    (p) => existing.find((item) => item.storageRef === p.storageRef) ?? p,
  )
  const localRefs = kept.filter((p) => p.storageRef.startsWith('device:')).map((p) => p.storageRef)
  const localOnly = localRefs.length > 0 || (files.length > 0 && support === false)
  const invalidPhotos =
    files.some((f) => !loaded.has(f)) ||
    (files.length > 0 && support === undefined) ||
    (localOnly && !!draft?.shared)
  function save() {
    if (!draft?.updatedAt || conflict || mutation.busy) return
    const { updatedAt, id, day, shared } = draft
    const note = pack(draft)
    if (note.length > 2000 || !draft.note.trim() || invalidPhotos) return
    const value = { id, day, shared, note }
    void mutation.run(
      async (signal) => {
        const uploaded =
          support && files.length ? await uploadJournalPhotos(request, files, signal, uploads.current) : []
        const photos = [...kept.filter((p) => !p.storageRef.startsWith('device:')), ...uploaded].map(
          attachmentRequestBody,
        )
        const commit = () =>
          writeNote(
            id,
            updatedAt,
            support && (files.length || draft.photos) ? { ...value, photos } : value,
            signal,
          )
        if (device.photos?.has(id) || (!support && files.length)) {
          await device.change(id, localRefs, support ? [] : files, commit)
        } else await commit()
      },
      () => {
        resetFiles()
        setSelectedId(id)
        setQuery('')
        setConflict(false)
        setDraft(null)
      },
    )
  }

  const date = (day: string) =>
    formatUiDate(day, locale, { day: '2-digit', month: '2-digit', year: 'numeric', timeZone: 'UTC' })
  const list = (
    <div className="grid min-w-0 content-start gap-1">
      {filtered.slice(0, compact ? 2 : undefined).map((entry) => {
        const item = unpack(entry)
        const active = !compact && entry.id === selected?.id
        return (
          <button
            key={entry.id}
            type="button"
            aria-pressed={active}
            disabled={!!draft}
            onClick={() => {
              if (compact) onShow?.(entry.id)
              else {
                setSelectedId(entry.id)
                setRemove(null)
              }
            }}
            className={`flex w-full min-w-0 cursor-pointer items-center gap-3 rounded-ui-md border-0 p-2 text-start disabled:cursor-default ${active ? 'bg-accent text-primary' : 'bg-transparent text-foreground hover:bg-muted'}`}
          >
            <img
              alt=""
              loading="lazy"
              className="size-15 shrink-0 rounded-ui-md object-cover"
              src={item.photos?.[0]?.url || illustration(item)}
            />
            <span className="grid min-w-0 flex-1 gap-1">
              <strong className="truncate text-ui-body">{item.title || item.note.split('\n')[0]}</strong>
              <span className="flex flex-wrap items-center gap-x-2 text-ui-caption text-muted-foreground">
                <time dateTime={entry.day}>{date(entry.day)}</time>
                {compact && <span className="rounded-full bg-muted px-2 py-0.5 text-ui-caption">
                  {t(entry.shared ? 'common.public' : 'profile.passportPrivate')}
                </span>}
              </span>
            </span>
            <ChevronRight className="shrink-0" size={18} />
          </button>
        )
      })}
    </div>
  )
  if (showcase && onShow) {
    if (!entries.length && readOnly && !data.loading && !data.error) return null
    return <section className="@container grid min-w-0 gap-3">
      <header className="flex items-center justify-between gap-2">
        <h2 className="m-0 text-lg font-bold tracking-tight @min-[560px]:text-[22px]">{t('profile.journeyDiary')}</h2>
        <Button variant="ghost" type="button" className="gap-1 px-0 text-primary" onClick={()=>onShow()}>
          {t(!entries.length&&!readOnly?'profile.travelWrite':'profile.travelViewAll')}<ChevronRight size={16}/>
        </Button>
      </header>
      {entries.length?<JourneySlide entries={entries.map(unpack)} date={date} cover={illustration} open={onShow}/>:<PageState data={data}/>}
    </section>
  }
  if (compact)
    return (
      <section className="grid min-w-0 content-start gap-3 rounded-ui-xl border border-border-subtle bg-card p-4">
        <header className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="m-0 text-ui-section font-bold">{t('profile.travelJournal')}</h2>
          <Button variant="ghost" className="text-primary" onClick={() => onShow?.()}>
            {t('profile.travelViewAll')}
          </Button>
        </header>
        {list}
        <PageState data={data} />
      </section>
    )

  return (
    <section className="@container grid min-w-0 gap-4">
      <header className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelJournal')}</h2>
        {!readOnly && !draft && (
          <Button size="lg" disabled={mutation.busy} onClick={start}>
            <SquarePen />
            {t('profile.travelWrite')}
          </Button>
        )}
      </header>
      {conflict || (draft && !draft.updatedAt) ? (
        <p role="alert">{t('profile.travelNoteConflict')}</p>
      ) : (
        (mutation.error || draftError) && <p role="alert">{t('profile.tripWriteFailed')}</p>
      )}
      <div className="grid min-w-0 gap-4 @min-[760px]:grid-cols-[minmax(250px,28%)_minmax(0,1fr)]">
        <aside className="grid min-w-0 content-start gap-4 rounded-ui-xl border border-solid border-border-subtle bg-card p-3 @min-[960px]:p-5">
          <SearchField
            aria-label={t('profile.previewFindEntries')}
            placeholder={t('profile.previewFindEntries')}
            value={query}
            onValueChange={setQuery}
          />
          <div className="max-h-52 overflow-y-auto @min-[760px]:max-h-[65dvh]">{list}</div>
          {entries.length > 0 && !filtered.length && (
            <p className="text-ui-label text-muted-foreground">{t('profile.travelNoResults')}</p>
          )}
          <PageState data={data} />
        </aside>
        {!readOnly && draft ? (
          <div className={paper + ' @max-[760px]:order-first'}>
            <form
              className="grid min-w-0 content-start gap-4"
              onSubmit={(e) => {
                e.preventDefault()
                save()
              }}
            >
              <label className={field}>
                {t('profile.previewDay')}
                <input
                  type="date"
                  min="1900-01-01"
                  max="2100-12-31"
                  required
                  className={input}
                  disabled={mutation.busy}
                  value={draft.day}
                  onChange={(e) => setDraft({ ...draft, day: e.target.value })}
                />
              </label>
              <label className={field}>
                {t('profile.travelTitle')}
                <input
                  className={input}
                  disabled={mutation.busy}
                  value={draft.title ?? ''}
                  onChange={(e) => setDraft({ ...draft, title: e.target.value })}
                />
              </label>
              <JournalLocation
                value={draft.place ?? ''}
                disabled={mutation.busy}
                onChange={(place) => setDraft({ ...draft, place })}
              />
              <JournalFiles
                photos={kept}
                files={files}
                busy={mutation.busy}
                onFiles={setFiles}
                onReady={(file) => setLoaded((prev) => new Set(prev).add(file))}
                onRemove={(ref) => setDraft({ ...draft, photos: kept.filter((p) => p.storageRef !== ref) })}
              />
              {(support === false || localOnly) && (
                <small className="text-muted-foreground">{t('profile.journalDevicePhotos')}</small>
              )}
              <label className={field}>
                {t('profile.travelNotes')}
                <textarea
                  required
                  rows={4}
                  maxLength={2000}
                  className={
                    handwriting +
                    ' min-h-32 w-full resize-y rounded-ui-md border border-solid border-border bg-transparent px-3 py-2 text-[19px] leading-8 text-foreground'
                  }
                  disabled={mutation.busy}
                  value={draft.note}
                  onChange={(e) => setDraft({ ...draft, note: e.target.value })}
                />
              </label>
              <span className="text-end text-ui-caption text-muted-foreground">
                {pack(draft).length} / 2000
              </span>
              <label className="flex items-center gap-2">
                <input
                  type="checkbox"
                  checked={draft.shared}
                  disabled={mutation.busy || (localOnly && !draft.shared)}
                  onChange={(e) => setDraft({ ...draft, shared: e.target.checked })}
                />
                {t('profile.travelShareNote')}
              </label>
              {draft.shared && (draft.place || files.length > 0 || kept.length > 0) && (
                <small role="status">
                  {t(localOnly ? 'profile.journalPrivateOnly' : 'profile.journalShareDetails')}
                </small>
              )}
              <div className="flex flex-wrap justify-end gap-2">
                <Button
                  type="button"
                  variant="outline"
                  disabled={mutation.busy}
                  onClick={() => {
                    setConflict(false)
                    resetFiles()
                    setDraft(null)
                  }}
                >
                  {t('common.cancel')}
                </Button>
                <Button
                  type="submit"
                  disabled={
                    mutation.busy ||
                    invalidPhotos ||
                    pack(draft).length > 2000 ||
                    conflict ||
                    !draft.updatedAt ||
                    !draft.note.trim()
                  }
                >
                  {t('common.save')}
                </Button>
              </div>
            </form>
          </div>
        ) : page ? (
          <article className={paper}>
            <header className="flex flex-wrap items-center gap-2 text-ui-body">
              <CalendarDays size={19} />
              <time dateTime={page.day}>{date(page.day)}</time>
              <span className="rounded-ui-md bg-accent px-2.5 py-1 text-ui-caption font-semibold text-primary">
                {t(page.shared ? 'common.public' : 'profile.passportPrivate')}
              </span>
              {!readOnly && (
                <div className="ms-auto flex flex-wrap items-center gap-1">
                  {remove?.id === page.id ? (
                    <>
                      <Button variant="outline" onClick={() => setRemove(null)}>
                        {t('common.cancel')}
                      </Button>
                      <Button
                        variant="destructive"
                        disabled={mutation.busy || !page.updatedAt}
                        onClick={() => {
                          const version = remove?.version
                          if (version)
                            void mutation.run(
                              (signal) =>
                                device.photos?.has(page.id)
                                  ? device.change(page.id, [], [], () =>
                                      writeNote(page.id, version, null, signal),
                                    )
                                  : writeNote(page.id, version, null, signal),
                              () => {
                                setConflict(false)
                                setRemove(null)
                              },
                            )
                        }}
                      >
                        {t('common.confirm')}
                      </Button>
                    </>
                  ) : (
                    <Button
                      variant="ghost"
                      size="icon"
                      aria-label={t('profile.travelRemove')}
                      disabled={mutation.busy || !page.updatedAt}
                      onClick={() => {
                        if (page.updatedAt) setRemove({ id: page.id, version: page.updatedAt })
                      }}
                    >
                      <Trash2 />
                    </Button>
                  )}
                  <Button
                    variant="outline"
                    size="icon"
                    aria-label={t('common.edit')}
                    className="bg-card text-primary"
                    disabled={mutation.busy || !page.updatedAt}
                    onClick={() => {
                      setConflict(false)
                      setRemove(null)
                      setDraft(page)
                    }}
                  >
                    <Pencil />
                  </Button>
                </div>
              )}
            </header>
            <h3 className={handwriting + ' my-5 text-[clamp(26px,2.6vw,44px)] leading-tight font-medium'}>
              {heading}
            </h3>
            {page.place && <JournalLocation value={page.place} />}
            {page.photos?.some((p) => p.url) ? (
              <JournalGallery key={page.id} photos={page.photos} place={page.place} day={page.day} />
            ) : (
              <JournalPhoto src={illustration(page)} />
            )}
            <p className={handwriting + ' m-0 text-[19px] leading-8 whitespace-pre-wrap'}>
              {useFirstLine ? page.note.slice(firstLine.length).trimStart() : page.note}
            </p>
          </article>
        ) : (
          <div className={paper}>
            <div className="flex items-center gap-3 text-primary">
              <NotebookPen size={22} />
              <span className={handwriting + ' text-3xl'}>{t('profile.travelJournal')}</span>
            </div>
            <JournalPhoto src={sunrise} />
          </div>
        )}
      </div>
    </section>
  )
}
