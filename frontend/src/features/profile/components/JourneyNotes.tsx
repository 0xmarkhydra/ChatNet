import JourneySlide from './JourneySlide'
import { useEffect, useRef, useState, Fragment } from 'react'
import { ChevronRight, LockKeyhole, Pencil, SquarePen, Trash2, ChevronLeft, Globe2 } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { SearchField } from '@/shared/ui/search-field'
import { useUiTranslation, useUiLocale, formatUiDate, formatUiNumber } from '@/shared/i18n/locale'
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
const paper =
  'relative min-w-0 overflow-hidden rounded-s-ui-sm rounded-e-ui-xl border border-solid border-border-subtle bg-amber-50 py-6 pe-5 ps-12 shadow-ui-md before:absolute before:inset-y-0 before:start-6 before:w-px before:bg-red-300 @3xl:pe-9 dark:bg-card'
const ruled = 'bg-[repeating-linear-gradient(transparent_0_31px,var(--color-border-subtle)_31px_32px)] text-lg leading-8 wrap-anywhere'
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
  const start = (note = '') => {
    setRemove(null)
    setConflict(false)
    setDraft({
      id: crypto.randomUUID(),
      day: new Date(Date.now() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 10),
      note,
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
      {filtered.map((entry, index) => {
        const item = unpack(entry)
        const active = entry.id === selected?.id
        const month = entry.day.slice(0, 7)
        return (
          <Fragment key={entry.id}>
          {month !== filtered[index - 1]?.day.slice(0, 7) && <h3 className="m-0 px-1 pt-3 text-ui-label font-bold text-muted-foreground">
            {formatUiDate(entry.day, locale, { month: 'long', year: 'numeric', timeZone: 'UTC' })}
          </h3>}
          <button
            type="button"
            aria-pressed={active}
            disabled={!!draft}
            onClick={() => {
              setSelectedId(entry.id)
              setRemove(null)
            }}
            className={`flex min-h-control-touch w-full min-w-0 cursor-pointer items-center gap-3 rounded-ui-md border-0 p-2 text-start disabled:cursor-default ${active ? 'bg-accent text-primary' : 'bg-transparent text-foreground hover:bg-muted'}`}
          >
            <time dateTime={entry.day} className="w-6 shrink-0 text-ui-section font-bold tabular-nums">{formatUiDate(entry.day, locale, { day: '2-digit', timeZone: 'UTC' })}</time>
            <span className="min-w-0 flex-1 truncate text-ui-label">{item.title || item.note.split('\n')[0]}</span>
          </button>
          </Fragment>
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
  if (compact) {
    const latest = entries[0] && unpack(entries[0])
    const first = latest?.note.split('\n')[0]
    return (
      <section className="flex min-w-0 flex-col gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-5">
        <header className="flex flex-wrap items-center justify-between gap-2">
          <h3 className="m-0 text-ui-body font-semibold">{t('profile.dashLatestEntry')}</h3>
          {latest && <time className="text-ui-caption text-muted-foreground" dateTime={latest.day}>{date(latest.day)}</time>}
        </header>
        {latest ? (
          <button type="button" onClick={() => onShow?.(latest.id)} className="grid min-w-0 cursor-pointer gap-2 border-0 bg-transparent p-0 text-start text-foreground hover:text-primary focus-visible:outline-2 focus-visible:outline-primary">
            <img alt="" loading="lazy" decoding="async" className="aspect-[3/1] w-full rounded-ui-lg object-cover" src={latest.photos?.[0]?.url || illustration(latest)} />
            <strong className="truncate">{latest.title || first}</strong>
            <span className="line-clamp-2 text-ui-label text-muted-foreground wrap-anywhere">{latest.title ? latest.note : latest.note.slice(first!.length).trim()}</span>
          </button>
        ) : !data.loading && !data.error && (
          <Button variant="outline" className="justify-self-start" onClick={() => onShow?.()}><SquarePen />{t('profile.travelWrite')}</Button>
        )}
        <PageState data={data} />
      </section>
    )
  }

  const position = filtered.findIndex((n) => n.id === page?.id)
  const total = formatUiNumber(filtered.length, locale) + (data.cursor ? '+' : '')
  const turn = 'flex min-h-control-touch cursor-pointer items-center gap-1 border-0 bg-transparent p-0 text-ui-label! font-semibold! text-foreground hover:text-primary'
  return (
    <section className="@container grid min-w-0 gap-4">
      <header className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="m-0 text-ui-display! font-bold">{t('profile.travelJournal')}</h2>
        {!readOnly && !draft && (
          <Button size="lg" disabled={mutation.busy} onClick={() => start()}>
            <SquarePen />
            {t('profile.travelWrite')}
          </Button>
        )}
      </header>
      {!readOnly && !draft && <div role="group" aria-label={t('profile.journalPrompts')} className="flex gap-2 overflow-x-auto pb-1">
        {(['profile.journalPromptBest', 'profile.journalPromptFood', 'profile.journalPromptPeople'] as const).map((key) => (
          <Button key={key} type="button" variant="outline" className="shrink-0 rounded-full border-dashed" disabled={mutation.busy}
            onClick={() => start(t(key) + '\n')}>{t(key)}</Button>
        ))}
      </div>}
      {conflict || (draft && !draft.updatedAt) ? (
        <p role="alert">{t('profile.travelNoteConflict')}</p>
      ) : (
        (mutation.error || draftError) && <p role="alert">{t('profile.tripWriteFailed')}</p>
      )}
      <div className="grid min-w-0 items-start gap-4 @2xl:grid-cols-[minmax(0,15rem)_minmax(0,1fr)]">
        <aside className="grid min-w-0 content-start gap-2 rounded-ui-xl border border-solid border-border-subtle bg-card p-3">
          <SearchField
            aria-label={t('profile.previewFindEntries')}
            placeholder={t('profile.previewFindEntries')}
            value={query}
            onValueChange={setQuery}
          />
          <span className="px-1 text-ui-caption text-muted-foreground">{t('profile.journalContents', { count: total })}</span>
          <div className="max-h-52 overflow-y-auto @2xl:max-h-[65dvh]">{list}</div>
          {entries.length > 0 && !filtered.length && (
            <p className="text-ui-label text-muted-foreground">{t('profile.travelNoResults')}</p>
          )}
          <PageState data={data} />
        </aside>
        {!readOnly && draft ? (
          <div className={paper + ' order-first @2xl:order-none'}>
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
              {!draft.note && <div className="flex flex-wrap gap-2" role="group" aria-label={t('profile.journalPrompts')}>
                {(['profile.journalPromptBest', 'profile.journalPromptFood', 'profile.journalPromptPeople'] as const).map((key) => (
                  <Button key={key} type="button" size="sm" variant="outline" className="h-auto min-w-0 rounded-full whitespace-normal" disabled={mutation.busy}
                    onClick={() => setDraft({ ...draft, note: t(key) + '\n' })}>{t(key)}</Button>
                ))}
              </div>}
              <label className={field}>
                {t('profile.travelNotes')}
                <textarea
                  required
                  rows={4}
                  maxLength={2000}
                  className="min-h-32 w-full resize-y rounded-ui-md border border-solid border-border bg-transparent px-3 py-2 text-lg leading-8 text-foreground"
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
            <header className="flex flex-wrap items-center gap-3">
              <time dateTime={page.day} className="flex items-center gap-3">
                <strong className="text-5xl font-bold leading-none tabular-nums text-orange-700">{formatUiDate(page.day, locale, { day: '2-digit', timeZone: 'UTC' })}</strong>
                <span className="grid text-ui-caption text-muted-foreground">
                  <span>{formatUiDate(page.day, locale, { weekday: 'long', timeZone: 'UTC' })}</span>
                  <span>{formatUiDate(page.day, locale, { month: 'long', year: 'numeric', timeZone: 'UTC' })}</span>
                </span>
              </time>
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
            <h3 className="mt-4 mb-2 text-2xl font-bold wrap-anywhere">{heading}</h3>
            <div className="flex flex-wrap items-center gap-2 text-ui-caption">
              {page.place && <JournalLocation value={page.place} />}
              <span className="flex items-center gap-1 rounded-full bg-muted px-3 py-1">
                {page.shared ? <Globe2 size={13} aria-hidden="true" /> : <LockKeyhole size={13} aria-hidden="true" />}
                {t(page.shared ? 'common.public' : 'profile.passportPrivate')}
              </span>
            </div>
            {page.photos?.some((p) => p.url) && <JournalGallery key={page.id} photos={page.photos} place={page.place} day={page.day} />}
            <p className={ruled + ' mt-4 mb-4 min-h-32 whitespace-pre-wrap'}>
              {useFirstLine ? page.note.slice(firstLine.length).trimStart() : page.note}
            </p>
            {filtered.length > 1 && <nav aria-label={t('profile.journalPages')} className="grid grid-cols-[1fr_auto_1fr] items-center gap-2 border-0 border-t border-solid border-border-subtle pt-2">
              {filtered[position + 1] ? <button type="button" className={turn + ' justify-self-start'} onClick={() => { setSelectedId(filtered[position + 1].id); setRemove(null) }}><ChevronLeft size={16} aria-hidden="true" />{t('profile.tripPagePrevious')}</button> : <span />}
              <span className="text-ui-caption tabular-nums text-muted-foreground">{t('profile.journalPageOf', { page: formatUiNumber(filtered.length - position, locale), total })}</span>
              {filtered[position - 1] ? <button type="button" className={turn + ' justify-self-end'} onClick={() => { setSelectedId(filtered[position - 1].id); setRemove(null) }}>{t('profile.tripPageNext')}<ChevronRight size={16} aria-hidden="true" /></button> : <span />}
            </nav>}
          </article>
        ) : (
          <div className={paper}>
            <p className={ruled + ' m-0 min-h-64 text-muted-foreground'}>{t(data.loading ? 'common.loading' : entries.length ? 'profile.travelNoResults' : 'profile.journalEmptyPage')}</p>
          </div>
        )}
      </div>
    </section>
  )
}
