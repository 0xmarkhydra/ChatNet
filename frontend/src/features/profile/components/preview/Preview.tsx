import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useState, useRef, type ReactNode } from 'react'
import {
  ArrowRight,
  ArrowUpRight,
  Award,
  BookOpen,
  Bookmark,
  CalendarDays,
  ChevronLeft,
  ChevronRight,
  Compass,
  Globe,
  Images,
  List,
  Lock,
  Map as MapIcon,
  MapPin,
  MapPinPlus,
  NotebookPen,
  Pause,
  Plane,
  Play,
  Plus,
  Route,
  Search,
  Share2,
  SquarePen,
  CheckCircle2,
  Grid2X2,
} from 'lucide-react'
import { useSearchParams } from 'react-router-dom'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { cn } from '@/shared/lib/utils'
import { matches } from '../JourneyPlaces'
import sample from './sample.json'
import {
  Art,
  Face,
  Faces,
  Row,
  Panel,
  LinkButton,
  Filters,
  Photo,
  RouteCard,
  DemoMap,
  date,
  card,
  field,
} from './parts'
import { Editor, type EditorKind } from './Editor'
const { locs, cities, countries, pictures, routes, landmark, badgeNames, conditions } = sample
const icons = [Compass, MapIcon, Route, Images, NotebookPen, Award, CalendarDays]
const tabs = ['overview', 'places', 'trips', 'memories', 'timeline', 'badges', 'year']
const places = locs.map((_, i) => i)
const storyPics = ['p0', 'p1', 'p2', 'street', 'sun', 'p5']
const destinations = ['Hà Nội', 'Vịnh Hạ Long', 'Huế', 'Hội An', 'Đà Lạt', 'Nha Trang']
const badgeProgress = [1, 1, 1, 1, 2, 3, 4, 5]
const controls =
  'size-10 data-[slot=button]:rounded-full border border-solid border-white/35 bg-black/30 text-white backdrop-blur-md hover:bg-black/50 hover:text-white'
type Album = (typeof sample.albums)[number] & { video?: boolean }
type Overlay = { name: string; body: ReactNode; wide?: boolean }
export default function Preview() {
  const t = useUiTranslation()
  const headers = [
    t('profile.travelOverview'),
    t('profile.travelPlaces'),
    t('profile.travelTrips'),
    t('profile.travelMemories'),
    t('profile.travelJournal'),
    t('profile.travelBadges'),
    t('profile.travelYear'),
    t('profile.travelCard'),
  ]

  const [params, setParams] = useSearchParams()
  const page = params.get('tab') === 'passport' ? 7 : Math.max(0, tabs.indexOf(params.get('tab') ?? 'overview'))
  const placeParam = params.get('place')
  const targetPlace = page === 1 && placeParam !== null && /^\d+$/.test(placeParam) && places.includes(Number(placeParam))
    ? Number(placeParam)
    : null
  const [trips, setTrips] = useState(sample.trips),
    [notes, setNotes] = useState(sample.notes),
    [albums, setAlbums] = useState<Album[]>(sample.albums)
  const [wishlist, setWishlist] = useState(sample.wish),
    [visits, setVisits] = useState(sample.visits)
  const [overlay, setOverlay] = useState<Overlay | null>(null),
    [editor, setEditor] = useState<EditorKind | null>(null)
  const [slide, setSlide] = useState(0),
    [play, setPlay] = useState(true),
    [year, setYear] = useState('2026')
  const [zone, setZone] = useState(0),
    [filter, setFilter] = useState(targetPlace !== null && !visits[targetPlace] ? 2 : 0),
    [search, setSearch] = useState(''),
    [noteId, setNote] = useState(0),
    [area, setArea] = useState(-1),
    [list, setList] = useState(false)
  const [start, setStart] = useState(0)
  const [columns, setColumns] = useState(3)
  useEffect(() => {
    const node = rail.current
    if (!node || page !== 1) return
    const measure = () => {
      const first = node.firstElementChild
      if (first) {
        setColumns(Math.max(1, Math.round((node.clientWidth + 16) / (first.clientWidth + 16))))
        setStart(Math.round(node.scrollLeft / (first.clientWidth + 16)))
      }
    }
    const observer = new ResizeObserver(measure)
    observer.observe(node)
    return () => observer.disconnect()
  }, [page, zone, filter, search, wishlist])
  const rail = useRef<HTMLDivElement>(null),
    pane = useRef<HTMLDivElement>(null)
  const visited = places.filter((i) => visits[i]),
    vn = visited.filter((i) => i < 34).length,
    nations = new Set(visited.map((i) => countries[i])).size
  const spots = [...new Set([...sample.spots, ...visited])]
  const idx = slide % spots.length,
    spot = spots[idx],
    note = notes[noteId]
  const name = destinations[spot] ?? cities[spot]
  const slots = places.filter(
    (i) =>
      (!zone || (zone === 1 ? i < 34 : i >= 34)) &&
      (filter === 0 ? visits[i] : filter === 1 ? wishlist.includes(i) : true) &&
      matches(locs[i] + ' ' + (landmark[i] ?? ''), search),
  )
  const [previousPage, setPreviousPage] = useState(page)
  if (previousPage !== page) {
    setPreviousPage(page)
    setFilter(targetPlace !== null && !visits[targetPlace] ? 2 : 0)
    setZone(0)
    setSearch('')
    setOverlay(null)
    setEditor(null)
    setStart(0)
    setArea(-1)
    setSlide(0)
  }
  useEffect(() => { pane.current?.scrollTo(0, 0) }, [page])
  useEffect(() => {
    if (targetPlace === null) return
    const node = rail.current?.querySelector<HTMLElement>('[data-place-id=place-' + targetPlace + ']')
    node?.scrollIntoView({ behavior: 'instant', block: 'nearest', inline: 'center' })
    node?.querySelector('button')?.focus({ preventScroll: true })
  }, [page, targetPlace])
  const go = (i: number, placeId?: number) => {
    setOverlay(null)
    setEditor(null)
    setSearch('')
    setZone(0)
    setFilter(i === 1 && placeId !== undefined && !visits[placeId] ? 2 : 0)
    setStart(0)
    setArea(-1)
    setSlide(0)
    setYear('2026')
    setPlay(true)
    setParams((prev) => {
      const q = new URLSearchParams(prev)
      q.set('tab', tabs[i] ?? 'passport')
      if (i === 1 && placeId !== undefined) q.set('place', String(placeId))
      else q.delete('place')
      return q
    })
    pane.current?.scrollTo(0, 0)
  }
  const open = (name: string, body: ReactNode, wide = false) => setOverlay({ name, body, wide })
  const edit = (kind: EditorKind) => {
    setOverlay(null)
    setEditor(kind)
  }
  const map = () => open(t('profile.footprint'), <DemoMap visited={visited} visits={visits} onPlace={place} />, true)
  const media = (i: number) => {
    const a = albums[i]
    open(
      a.name,
      <div className="grid gap-3">
        {a.video ? (
          <video controls src={a.pic} className="max-h-[60vh] w-full" />
        ) : (
          <Art pic={a.pic} className="max-h-[60vh] w-full rounded-xl object-contain" />
        )}
        <Row>
          <span>{locs[a.place]}</span>
          <div>
            <Button
              variant="ghost"
              onClick={() => media((i + albums.length - 1) % albums.length)}
              aria-label={t('profile.previewPrevious')}
            >
              <ChevronLeft />
            </Button>
            <Button variant="ghost" onClick={() => media((i + 1) % albums.length)} aria-label="Sau">
              <ChevronRight />
            </Button>
          </div>
        </Row>
      </div>,
      true,
    )
  }
  const trip = (i: number) => {
    const item = trips[i]
    open(
      item.name,
      <div className="grid gap-4">
        <Art pic={item.pic} className="h-52 w-full rounded-xl object-cover" />
        <Row>
          <strong>
            {date(item.start)} – {date(item.end)}
          </strong>
          <Faces ids={item.who} />
        </Row>
        {item.days.map((day, j) => (
          <div key={j} className="grid gap-2 rounded-xl bg-muted p-4">
            <strong>{t('profile.previewDay') + ' ' + (j + 1)}</strong>
            {day.map((s, k) => (
              <div key={k}>{s}</div>
            ))}
          </div>
        ))}
        <Button onClick={() => edit({ type: 'trip', index: i })}>
          <SquarePen />
          {t('profile.previewEditItinerary')}
        </Button>
      </div>,
    )
  }
  const toggle = (i: number) => setWishlist((old) => (old.includes(i) ? old.filter((v) => v !== i) : [...old, i]))
  const place = (i: number) =>
    open(
      locs[i],
      <div className="grid gap-4">
        <Art pic={pictures[i]} className="h-56 w-full rounded-xl object-cover" />
        <strong>
          {landmark[i] || cities[i]} · {visits[i] ?? 0} {t('profile.previewCheckIns')}
        </strong>
        <Row>
          <Button
            variant="outline"
            onClick={() => {
              toggle(i)
              setOverlay(null)
            }}
          >
            <Bookmark />
            {wishlist.includes(i) ? t('profile.previewUnsave') : t('profile.travelWish')}
          </Button>
          <Button onClick={() => edit({ type: 'check', place: i })}>
            <MapPinPlus />
            Check-in
          </Button>
        </Row>
        {albums.map((a, k) => a.place === i && <Photo key={k} pic={a.pic} label={a.name} onClick={() => media(k)} />)}
      </div>,
    )
  const showNote = (i: number) => {
    setNote(i)
    go(4)
  }
  const find = () =>
    open(
      t('profile.previewSearch'),
      <Finder
        items={[
          ...trips.map((x, i) => ({ label: x.name, pic: x.pic, open: () => trip(i) })),
          ...notes.map((x, i) => ({ label: x.name, pic: x.pic, open: () => showNote(i) })),
          ...albums.map((x, i) => ({ label: x.name, pic: x.pic, open: () => media(i) })),
          ...locs.map((label, i) => ({ label, pic: pictures[i], open: () => place(i) })),
        ]}
      />,
    )
  useEffect(() => {
    if (page !== 6 || !play || year !== '2026' || overlay || editor) return
    const id = setInterval(() => {
      if (!document.hidden) setSlide((v) => (v + 1) % spots.length)
    }, 5000)
    return () => clearInterval(id)
  }, [page, play, year, spots.length, overlay, editor])
  useEffect(() => {
    const key = (e: KeyboardEvent) => {
      if (e.key === '/' && !overlay && !editor && !(e.target instanceof HTMLInputElement)) {
        e.preventDefault()
        find()
      }
    }
    window.addEventListener('keydown', key)
    return () => window.removeEventListener('keydown', key)
  })
  const nav = (
    <nav
      aria-label={t('profile.travelJourney')}
      className="flex gap-1 overflow-x-auto [scrollbar-width:none] lg:flex-col"
    >
      {routes.map(([id, label], i) => {
        const Icon = icons[i]
        return (
          <div
            key={id}
            className={cn(
              'shrink-0',
              i === 5 && 'lg:mt-2 lg:border-0 lg:border-t lg:border-solid lg:border-border-subtle lg:pt-3',
            )}
          >
            <Button
              variant="ghost"
              aria-current={page === i ? 'page' : undefined}
              onClick={() => go(i)}
              className={cn(
                'h-11 w-full justify-start gap-4 rounded-xl px-4 text-muted-foreground',
                page === i && 'bg-primary/10 text-primary',
              )}
            >
              <Icon className="size-5" />
              <span className="text-sm">{label}</span>
            </Button>
          </div>
        )
      })}
    </nav>
  )
  function story(annual = false) {
    return (
      <div
        className={cn(
          'relative isolate flex min-h-64 flex-col justify-between overflow-hidden bg-muted p-5 text-white',
          annual ? 'rounded-2xl sm:h-106.25' : 'sm:h-96.5',
        )}
      >
        <Art pic={storyPics[spot] ?? pictures[spot]} className="absolute inset-0 -z-20 size-full object-cover" />
        <div className="absolute inset-0 -z-10 bg-linear-to-t from-slate-950/80 via-transparent to-slate-950/20" />
        {annual ? (
          <span />
        ) : (
          <Row>
            <strong className="flex items-center gap-2 text-sm drop-shadow-md">
              <Compass size={19} />
              {t('profile.previewMyFootprints')}
            </strong>
            <Button
              variant="ghost"
              className="bg-black/30 text-white backdrop-blur-md hover:bg-black/50 hover:text-white"
              onClick={map}
            >
              <MapIcon />
              {t('profile.previewMap')}
            </Button>
          </Row>
        )}
        <div>
          <Row>
            <button
              className="grid cursor-pointer gap-2 border-0 bg-transparent p-0 text-start text-white drop-shadow-md"
              onClick={() => (annual ? place(spot) : go(1, spot))}
            >
              <strong className={annual ? 'text-4xl sm:text-5xl' : 'text-3xl sm:text-preview-title'}>{name}</strong>
              <span className={cn('flex items-center gap-1 text-sm', annual && 'order-first')}>
                <MapPin size={16} />
                {spot < 34 ? cities[spot] : countries[spot]} ·{' '}
                {annual ? year : visits[spot] + ' ' + t('profile.previewCheckIns')}
                <ChevronRight size={15} />
              </span>
            </button>
            <div className="flex items-center gap-2 self-end">
              <Button
                size="icon"
                className={controls}
                aria-label={t('profile.previewPrevious')}
                onClick={() => setSlide((idx + spots.length - 1) % spots.length)}
              >
                <ChevronLeft />
              </Button>
              {annual && (
                <Button
                  size="icon"
                  aria-label={play ? t('profile.travelPause') : t('profile.previewPlay')}
                  className={controls}
                  onClick={() => setPlay(!play)}
                >
                  {play ? <Pause /> : <Play />}
                </Button>
              )}
              <Button
                size="icon"
                className={controls}
                aria-label="Sau"
                onClick={() => setSlide((idx + 1) % spots.length)}
              >
                <ChevronRight />
              </Button>
              {annual && (
                <b className="hidden sm:block">
                  {idx + 1} / {spots.length}
                </b>
              )}
            </div>
          </Row>
          <div className={cn('mt-3 flex gap-1', !annual && 'max-w-56')}>
            {spots.map((v, i) => (
              <button
                key={v}
                aria-label={locs[v]}
                onClick={() => setSlide(i)}
                className={cn(
                  'h-1 flex-1 cursor-pointer rounded-full border-0 p-0',
                  i === idx ? 'bg-white' : 'bg-white/35',
                )}
              />
            ))}
          </div>
        </div>
      </div>
    )
  }
  const stats = [
    [nations, t('profile.previewCountries'), 1],
    [trips.length, t('profile.travelTrips'), 2],
    [albums.length, t('profile.travelMemories'), 3],
    [notes.length, t('profile.travelJournal'), 4],
  ] as const
  const featured = trips[0]
  const split = 'grid min-w-0 gap-4 @preview-columns:grid-cols-[minmax(0,1.92fr)_minmax(0,1fr)]'
  const albumTile = (a: Album, i: number) => (
    <Photo key={i} pic={a.pic} label={a.name} video={a.video} onClick={() => media(i)} />
  )
  const noteRow = (i: number) => (
    <button
      key={i}
      className={cn(
        'flex w-full cursor-pointer items-center gap-3 rounded-xl border-0 bg-transparent p-2 text-start text-foreground hover:bg-muted',
        page === 4 && noteId === i && 'bg-accent text-primary',
      )}
      onClick={() => (page === 4 ? setNote(i) : showNote(i))}
    >
      <Art pic={notes[i].pic} className="size-14 rounded-xl object-cover" />
      <span className="min-w-0 flex-1">
        <strong className="block truncate text-sm">{notes[i].name}</strong>
        <small>{date(notes[i].date)}</small>
      </span>
      <ChevronRight size={16} />
    </button>
  )
  const home = (
    <>
      <div className={split}>
        <div className={cn(card, 'flex flex-col overflow-hidden')}>
          {story()}
          <div className="grid flex-1 grid-cols-2 items-center gap-y-3 py-4 sm:grid-cols-4">
            {stats.map(([value, label, target], i) => (
              <button
                key={label}
                onClick={() => go(target)}
                className={cn(
                  'grid cursor-pointer gap-1 border-0 bg-transparent px-5 text-start text-foreground hover:text-primary',
                  i > 0 && 'border-l border-solid border-border-subtle',
                )}
              >
                <strong className="text-2xl">{value}</strong>
                <span className="text-sm text-muted-foreground">{label}</span>
              </button>
            ))}
          </div>
        </div>
        <div className="grid min-w-0 gap-4">
          <Panel
            title={t('profile.featuredTrips')}
            action={
              <LinkButton onClick={() => go(2)}>
                <ArrowRight />
                {t('profile.travelFilterAll')}
              </LinkButton>
            }
          >
            <button
              onClick={() => trip(0)}
              className="grid cursor-pointer gap-3 border-0 bg-transparent p-0 text-start text-foreground"
            >
              <Art pic={featured.pic} className="h-32 w-full rounded-xl object-cover" />
              <strong className="text-lg">{featured.name}</strong>
              <small className="-mt-2 text-muted-foreground">
                {date(featured.start)} – {date(featured.end)}
              </small>
            </button>
            <Row>
              <Faces ids={featured.who} />
              <LinkButton onClick={() => trip(0)}>
                <ArrowUpRight />
                {t('profile.previewDetails')}
              </LinkButton>
            </Row>
          </Panel>
          <button
            onClick={() => go(5)}
            className={cn(card, 'grid cursor-pointer gap-3 p-4 text-start text-foreground hover:border-primary/40')}
          >
            <Row>
              <strong className="text-lg">{t('profile.previewTravelMilestones')}</strong>
              <ChevronRight size={18} />
            </Row>
            <div className="flex items-center gap-3">
              <Art pic="seal1" className="size-16 drop-shadow-md" />
              <div>
                <strong>{badgeNames[1]}</strong>
                <div className="text-sm text-muted-foreground">{t('profile.previewUnlockedOfBadges')}</div>
              </div>
            </div>
            <div className="flex gap-1">
              {badgeNames.map((n, i) => (
                <span key={n} className={cn('h-1.5 flex-1 rounded-full', i < 4 ? 'bg-teal-600' : 'bg-muted')} />
              ))}
            </div>
          </button>
        </div>
      </div>
      <div className={split}>
        <Panel
          title={t('profile.previewRecentMemories')}
          action={
            <LinkButton onClick={() => go(3)}>
              <ArrowRight />
              {t('profile.travelViewAll')}
            </LinkButton>
          }
        >
          <div className="grid grid-cols-3 gap-3">{albums.slice(0, 3).map(albumTile)}</div>
        </Panel>
        <Panel
          title={t('profile.travelJournal')}
          action={
            <Button size="sm" variant="secondary" className="text-primary" onClick={() => edit({ type: 'note' })}>
              <SquarePen />
              {t('profile.travelWrite')}
            </Button>
          }
        >
          {notes.slice(0, 2).map((_, i) => noteRow(i))}
        </Panel>
      </div>
    </>
  )

  const action = [
    <LinkButton onClick={() => go(6)}>
      <CalendarDays />
      {t('profile.travelYear')}
    </LinkButton>,
    <div className="flex gap-2">
      <Button variant="outline" onClick={map}>
        <MapIcon />
        {t('profile.previewMap')}
      </Button>
      <Button
        onClick={() =>
          open(
            t('profile.previewSavePlace'),
            <Finder
              items={locs.map((label, i) => ({
                label,
                pic: pictures[i],
                open: () => {
                  setWishlist((old) => [...new Set([i, ...old])])
                  setOverlay(null)
                  setFilter(1)
                  setZone(0)
                  setSearch('')
                },
              }))}
            />,
          )
        }
      >
        <Bookmark />
        {t('profile.previewSavePlace')}
      </Button>
    </div>,
    <Button onClick={() => edit({ type: 'trip' })}>
      <Plus />
      {t('profile.previewCreateTrip')}
    </Button>,
    <Button onClick={() => edit({ type: 'media' })}>
      <Plus />
      {t('profile.previewAddMemory')}
    </Button>,
    <Button onClick={() => edit({ type: 'note' })}>
      <SquarePen />
      {t('profile.travelWrite')}
    </Button>,
    <div className="grid w-40 gap-2 text-sm text-primary">
      {t('profile.previewUnlocked')}
      <span className="h-1.5 rounded-full bg-accent">
        <span className="block h-full w-1/2 rounded-full bg-primary" />
      </span>
    </div>,
    <div className="flex gap-3">
      <select
        aria-label={t('profile.previewYear')}
        className={field}
        value={year}
        onChange={(e) => setYear(e.target.value)}
      >
        <option>2026</option>
        <option>2025</option>
      </select>
      <Button
        disabled={year !== '2026'}
        onClick={() =>
          open(
            t('profile.previewShare'),
            <div className="grid gap-4">
              <Art pic={pictures[spot]} className="h-52 w-full rounded-xl object-cover" />
              <strong>
                {name} · {year}
              </strong>
              <Button
                onClick={async () => {
                  await navigator.clipboard.writeText(
                    name + ' · ' + year + ' · ' + nations + ' ' + t('profile.previewCountriesCount'),
                  )
                  setOverlay(null)
                }}
              >
                {t('profile.previewCopyRecap')}
              </Button>
            </div>,
          )
        }
      >
        <Share2 />
        {t('profile.previewShare')}
      </Button>
    </div>,
    <Button onClick={map}>
      <Globe />
      {t('profile.previewMap')}
    </Button>,
  ][page]
  const reset = (i: number) => {
    setFilter(i)
    setStart(0)
  }
  const empty = (
    <div className={cn(card, 'p-10 text-center text-muted-foreground')}>{t('profile.previewNoMatchingDataYet')}</div>
  )
  const regions = places.filter((i) => !zone || (zone === 1 ? i < 34 : i >= 34))
  function body() {
    switch (page) {
      case 1:
        return (
          <>
            <Row>
              <Filters
                options={[t('profile.travelFilterAll'), t('profile.travelMapVietnam'), t('profile.travelAbroad')]}
                value={zone}
                change={(i) => {
                  setZone(i)
                  setStart(0)
                }}
              />
              <small>
                {nations} {t('profile.previewCountriesSeparator')}
                {visited.length} {t('profile.previewDestinations')}
              </small>
            </Row>
            <div className={cn(card, 'flex flex-wrap items-center justify-between gap-2 p-2')}>
              <Filters
                options={[
                  t('profile.travelVisited') + '  ' + regions.filter((i) => visits[i]).length,
                  t('profile.travelWish') + '  ' + regions.filter((i) => wishlist.includes(i)).length,
                  t('profile.travelFilterAll') + '  ' + regions.length,
                ]}
                value={filter}
                change={reset}
              />
              <input
                className={field}
                placeholder={t('profile.previewFindDestinations')}
                value={search}
                onChange={(e) => {
                  setSearch(e.target.value)
                  setStart(0)
                }}
              />
            </div>
            <Row>
              <strong className="text-lg">
                {filter === 0
                  ? t('profile.previewMyFootprints')
                  : filter === 1
                    ? t('profile.travelWish')
                    : t('profile.previewAllDestinations')}
              </strong>
              <div className="flex items-center gap-2 text-sm">
                {slots.length ? start + 1 : 0}–{Math.min(start + columns, slots.length)} / {slots.length}
                {[-1, 1].map((n) => (
                  <Button
                    key={n}
                    variant="outline"
                    size="icon"
                    aria-label={n < 0 ? t('profile.previewPrevious') : 'Sau'}
                    onClick={() =>
                      rail.current?.scrollBy({
                        left: n * (rail.current.firstElementChild!.clientWidth + 16),
                        behavior: 'smooth',
                      })
                    }
                    disabled={slots.length === 0 || (n < 0 ? start === 0 : start >= slots.length - columns)}
                  >
                    {n < 0 ? <ChevronLeft /> : <ChevronRight />}
                  </Button>
                ))}
              </div>
            </Row>
            {!slots.length ? (
              empty
            ) : (
              <div
                key={filter + '-' + zone + search}
                ref={rail}
                onScroll={(e) =>
                  setStart(
                    Math.round(e.currentTarget.scrollLeft / (e.currentTarget.firstElementChild!.clientWidth + 16)),
                  )
                }
                className="grid snap-x snap-mandatory auto-cols-[85%] grid-flow-col gap-4 overflow-x-auto pb-5 [scrollbar-color:var(--soco-blue)_transparent] @preview-pair:auto-cols-[calc((100%-16px)/2)] @journey-wide:auto-cols-[calc((100%-32px)/3)]"
              >
                {slots.map((i) => (
                  <div key={i} data-place-id={'place-' + i} className={cn(card, 'relative snap-start overflow-hidden', targetPlace === i && 'border-primary')}>
                    <button
                      aria-current={targetPlace === i ? 'location' : undefined}
                      onClick={() => place(i)}
                      className="block w-full cursor-pointer border-0 bg-transparent p-0 text-start text-foreground"
                    >
                      <div className="relative isolate flex h-60 flex-col justify-end gap-2 bg-linear-to-t from-black/80 to-transparent p-5 text-white">
                        <Art pic={pictures[i]} className="absolute inset-0 -z-20 size-full object-cover" />
                        <div className="absolute inset-0 -z-10 bg-linear-to-t from-black/80 to-transparent" />
                        <strong className="text-2xl">{cities[i]}</strong>
                        <span className="flex items-center gap-1">
                          <MapPin size={16} />
                          {landmark[i] || countries[i]}
                        </span>
                      </div>
                      <span className="flex justify-between p-4 text-sm">
                        {visits[i] ?? 0} {t('profile.previewCheckIns')}
                        <span className="ms-auto text-primary">{t('profile.previewExplore')}</span>
                      </span>
                    </button>
                    <Button
                      aria-label={t('profile.travelWish') + ' ' + locs[i]}
                      aria-pressed={wishlist.includes(i)}
                      size="icon"
                      variant="secondary"
                      onClick={() => toggle(i)}
                      className="absolute end-3 top-3 rounded-full bg-card"
                    >
                      <Bookmark className={wishlist.includes(i) ? 'fill-primary text-primary' : ''} />
                    </Button>
                  </div>
                ))}
              </div>
            )}
            <Row>
              <small>{t('profile.previewBookmarkAPhotoTo')}</small>
              <LinkButton onClick={() => reset(1)}>
                <ArrowRight />
                {t('profile.previewViewWishList')}
              </LinkButton>
            </Row>
          </>
        )
      case 2:
        return trips.map((item, i) => <RouteCard key={i} item={item} index={i} onClick={() => trip(i)} />)
      case 3: {
        const selection = albums
          .map((a, i) => ({ a, i }))
          .filter(({ a }) => (area === -1 || a.place === area) && (!filter || (filter === 2 ? !!a.video : !a.video)))
        return (
          <>
            <Row>
              <Filters
                value={filter}
                change={reset}
                options={[
                  t('profile.travelFilterAll'),
                  t('profile.travelFilterPhotos'),
                  t('profile.travelFilterVideos'),
                ]}
              />
              <div className="flex gap-2">
                <select
                  className={field}
                  aria-label={t('profile.travelPlaces')}
                  value={area}
                  onChange={(e) => setArea(+e.target.value)}
                >
                  <option value="-1">{t('profile.previewAllPlaces')}</option>
                  {[...new Set(albums.map((a) => a.place))].map((i) => (
                    <option key={i} value={i}>
                      {locs[i]}
                    </option>
                  ))}
                </select>
                <Button
                  variant="outline"
                  size="icon"
                  aria-label={t('profile.previewChangeLayout')}
                  onClick={() => setList(!list)}
                >
                  {list ? <Grid2X2 /> : <List />}
                </Button>
              </div>
            </Row>
            {selection.length ? (
              <div className={cn('grid gap-4', !list && 'grid-cols-2 @preview-trio:grid-cols-3')}>
                {selection.map(({ a, i }) => albumTile(a, i))}
              </div>
            ) : (
              empty
            )}
          </>
        )
      }
      case 4:
        return (
          <div className="grid items-stretch gap-4 @preview-gallery:grid-cols-[28%_minmax(0,1fr)]">
            <div className={cn(card, 'grid min-w-0 content-start gap-2 p-3')}>
              <input
                value={search}
                placeholder={t('profile.previewFindEntries')}
                className={field}
                onChange={(e) => setSearch(e.target.value)}
              />
              {notes.map((a, i) => matches(a.name, search) && noteRow(i))}
            </div>
            <article className="grid content-start gap-4 overflow-hidden rounded-2xl border border-solid border-orange-100 bg-preview-paper bg-[repeating-linear-gradient(transparent_0_31px,#eedfcb_32px)] p-6 text-slate-900">
              <Row>
                <div className="flex items-center gap-2 text-sm">
                  <CalendarDays size={16} />
                  {date(note.date)}
                  <small className="rounded-full bg-blue-50 px-3 py-1 text-blue-700">
                    {t('profile.passportPrivate')}
                  </small>
                </div>
                <Button
                  size="icon"
                  variant="outline"
                  aria-label={t('profile.previewEditNote')}
                  onClick={() => edit({ type: 'note', index: noteId })}
                >
                  <SquarePen />
                </Button>
              </Row>
              <strong className="font-[Segoe_Print,Georgia,serif] text-4xl font-medium italic">{note.name}</strong>
              <span className="flex gap-1 text-sm text-blue-700">
                <MapPin size={16} />
                {landmark[note.place] || locs[note.place]}
              </span>
              <div className="relative my-3">
                <Art
                  pic={note.pic}
                  className="aspect-[2.1] w-full -rotate-1 border-6 border-solid border-white object-cover shadow-md"
                />
                <span className="absolute -top-3 left-2/5 h-5 w-32 -rotate-6 bg-amber-200/40" />
                <Art
                  pic="coffee"
                  className="absolute -bottom-2 end-0 aspect-[1.25] w-1/4 rotate-6 border-6 border-b-16 border-solid border-white object-cover shadow-lg"
                />
              </div>
              <p className="m-0 whitespace-pre-wrap wrap-anywhere font-[Segoe_Print,Georgia,serif] text-xl leading-8 italic">
                {note.body}
              </p>
            </article>
          </div>
        )
      case 5:
        return (
          <>
            <Filters
              value={filter}
              change={reset}
              options={[t('profile.travelFilterAll'), t('profile.travelUnlocked'), t('profile.travelLocked')]}
            />
            <div className="grid grid-cols-2 gap-4 @preview-gallery:grid-cols-4">
              {badgeNames.map((label, i) =>
                !filter || filter === (i < 4 ? 1 : 2) ? (
                  <button
                    key={i}
                    onClick={() =>
                      open(
                        label,
                        <div className="grid justify-items-center gap-4">
                          <Art pic={'seal' + i} className="size-44" />
                          {conditions[i]}
                          <strong>{i < 4 ? t('profile.travelUnlocked') : '1 / ' + badgeProgress[i]}</strong>
                        </div>,
                      )
                    }
                    className={cn(
                      card,
                      'relative grid cursor-pointer justify-items-center gap-2 bg-radial-[at_50%_25%] from-accent to-transparent p-5 text-center text-foreground transition-transform hover:-translate-y-1',
                    )}
                  >
                    <span className="absolute end-3 top-3 flex gap-1 text-xs text-primary">
                      {i < 4 ? (
                        <CheckCircle2 size={15} />
                      ) : (
                        <>
                          <Lock size={14} />1 / {badgeProgress[i]}
                        </>
                      )}
                    </span>
                    <Art
                      pic={'seal' + i}
                      className={cn('my-2 size-28 drop-shadow-md', i >= 4 && 'opacity-65 grayscale-50')}
                    />
                    <strong>{label}</strong>
                    <small className="text-muted-foreground">{conditions[i]}</small>
                    {i >= 4 && <progress value={1} max={badgeProgress[i]} className="h-1.5 w-4/5 accent-primary" />}
                  </button>
                ) : null,
              )}
            </div>
          </>
        )
      case 6:
        return year !== '2026' ? (
          empty
        ) : (
          <>
            {story(true)}
            <div className="grid grid-cols-2 gap-4 @preview-grid:grid-cols-4">
              {[Globe, MapPin, Route, Images].map((Icon, i) => (
                <button
                  key={i}
                  className={cn(
                    card,
                    'flex cursor-pointer items-center gap-3 p-4 text-start text-foreground hover:border-primary',
                  )}
                  onClick={() => go([1, 1, 2, 3][i])}
                >
                  <span
                    className={cn(
                      'grid size-11 place-items-center rounded-xl',
                      [
                        'bg-teal-50 text-teal-700',
                        'bg-blue-50 text-blue-700',
                        'bg-orange-50 text-orange-700',
                        'bg-sky-50 text-sky-700',
                      ][i],
                    )}
                  >
                    <Icon />
                  </span>
                  <span className="grid flex-1">
                    <strong className="text-2xl">{[nations, vn, trips.length, albums.length][i]}</strong>
                    <small>
                      {
                        [
                          t('profile.previewCountries'),
                          t('profile.previewProvincesInVietnam'),
                          t('profile.travelTrips'),
                          t('profile.travelMemories'),
                        ][i]
                      }
                    </small>
                  </span>
                  <ArrowUpRight size={16} />
                </button>
              ))}
            </div>
            <div className="grid gap-4 sm:grid-cols-2">
              {trips
                .map((t, i) => ({ ...t, i }))
                .sort((a, b) => b.start.localeCompare(a.start))
                .map((t) => (
                  <button
                    key={t.i}
                    onClick={() => trip(t.i)}
                    className={cn(card, 'flex cursor-pointer items-center gap-3 p-3 text-start text-foreground')}
                  >
                    <Art pic={t.pic} className="size-16 rounded-xl object-cover" />
                    <span className="grid flex-1">
                      <strong>{t.name}</strong>
                      <small>
                        {date(t.start)} – {date(t.end)}
                      </small>
                    </span>
                    <ChevronRight size={18} />
                  </button>
                ))}
            </div>
          </>
        )
      case 7:
        return (
          <>
            <div
              className={cn(card, 'flex items-center gap-5 bg-linear-to-r from-blue-950 to-sky-800 p-8 text-white')}
            >
              <Art pic="me" className="size-24 rounded-full object-cover" />
              <div className="grid gap-2">
                <strong className="text-2xl">{sample.displayName}</strong>
                {sample.handle}
                <span>
                  {nations} {t('profile.previewCountriesSeparator')}
                  {vn} {t('profile.previewProvinces')}
                </span>
              </div>
            </div>
            <div className="grid gap-4 sm:grid-cols-3">
              {spots.map((i) => (
                <Photo key={i} pic={pictures[i]} label={locs[i]} onClick={() => place(i)} />
              ))}
            </div>
          </>
        )
      default:
        return home
    }
  }
  return (
    <section className="flex min-h-0 min-w-0 flex-1 flex-col bg-preview-page text-profile-detail text-foreground dark:bg-background">
      <header className="border-0 border-b border-solid border-border-subtle bg-card">
        <div className="mx-auto flex min-h-17 max-w-375 flex-wrap items-center gap-3 px-3 py-2 sm:gap-5.5 sm:px-6.75">
          <button
            className="flex flex-1 cursor-pointer items-center gap-3 border-0 bg-transparent p-0 text-foreground lg:w-54.5 lg:flex-none"
            onClick={() => go(0)}
          >
            <span className="grid size-8 place-items-center rounded-lg bg-primary text-white">
              <Plane size={19} />
            </span>
            <span className="text-xl font-bold">{t('profile.travelJourney')}</span>
          </button>
          <button
            onClick={find}
            className="order-last flex h-11 w-full cursor-pointer items-center gap-3 rounded-xl border-0 bg-muted px-4 text-start text-muted-foreground sm:order-none sm:max-w-138 sm:flex-1"
          >
            <Search size={18} className="text-primary" />
            <span className="flex-1 truncate">{t('profile.travelSearch')}</span>
            <kbd className="rounded-md bg-card px-2 py-1">/</kbd>
          </button>
          <Button variant="ghost" aria-label={t('profile.travelCard')} className="ms-auto" onClick={() => go(7)}>
            <BookOpen />
            <span className="hidden md:block">{t('profile.travelCard')}</span>
          </Button>
          <Button className="h-11 px-6 shadow-md" onClick={() => edit({ type: 'check' })}>
            <MapPinPlus />
            Check-in
          </Button>
        </div>
      </header>
      <div ref={pane} className="min-h-0 flex-1 overflow-y-auto [scrollbar-gutter:stable]">
        <div className="mx-auto grid max-w-375 grid-cols-1 items-start gap-5.5 px-3 py-5.5 sm:px-6.75 lg:grid-cols-[218px_minmax(0,1fr)]">
          <div className="grid min-w-0 gap-4 lg:sticky lg:top-5">
            <div className={cn(card, 'min-w-0 p-2.5')}>
              <button
                onClick={() => go(7)}
                className="mb-2 hidden w-full cursor-pointer items-center gap-3 border-0 border-b border-solid border-border-subtle bg-transparent px-3 py-4 text-start text-foreground lg:flex"
              >
                <Face pic="me" />
                <span className="grid gap-1">
                  <strong>{sample.displayName}</strong>
                  <small className="text-muted-foreground">{sample.handle}</small>
                </span>
              </button>
              {nav}
            </div>
            <button
              onClick={() => go(1)}
              className={cn(card, 'hidden cursor-pointer gap-3 p-5 text-start text-foreground lg:grid')}
            >
              <strong>{t('profile.previewExploreVietnam')}</strong>
              <span className="grid grid-cols-[repeat(34,1fr)] overflow-hidden rounded-full bg-accent">
                {Array.from({ length: 34 }, (_, i) => (
                  <span key={i} className={cn('h-1.5', i < vn && 'bg-primary')} />
                ))}
              </span>
              <small>
                {vn} / 34 {t('profile.previewProvinces')}
              </small>
              <span className="flex items-center gap-2 text-sm text-primary">
                <Globe size={16} />
                {nations} {t('profile.previewCountriesCount')}
              </span>
            </button>
          </div>
          <div className="@container grid min-w-0 grid-cols-1 gap-4">
            <Row>
              <h1 className="m-0"><span className="block text-2xl font-bold">{headers[page]}</span></h1>
              {action}
            </Row>
            {body()}
            <footer className="flex items-center justify-end gap-2 text-xs text-muted-foreground">
              {t('profile.previewVSampleData')}
              <Button size="sm" variant="ghost" onClick={() => setParams({ demo: '0' })}>
                {t('profile.previewUseRealData')}
              </Button>
            </footer>
          </div>
        </div>
      </div>
      <Dialog
        open={!!overlay}
        onOpenChange={(v) => {
          if (!v) setOverlay(null)
        }}
      >
        <DialogContent className={overlay?.wide ? 'max-w-275' : 'max-w-xl'} aria-describedby={undefined}>
          <DialogTitle>{overlay?.name}</DialogTitle>
          {overlay?.body}
        </DialogContent>
      </Dialog>
      {editor && (
        <Editor
          kind={editor}
          close={() => setEditor(null)}
          trip={trips[editor.index ?? -1]}
          note={notes[editor.index ?? -1]}
          saveTrip={(t) => {
            const i = editor.index
            setTrips((old) => (i == null ? [t, ...old] : old.map((x, j) => (i === j ? t : x))))
            go(2)
          }}
          saveNote={(n) => {
            const i = editor.index
            setNotes((old) => (i == null ? [n, ...old] : old.map((x, j) => (i === j ? n : x))))
            showNote(i ?? 0)
          }}
          saveMedia={(a) => {
            if (editor.type === 'check') {
              setVisits((old) => places.map((i) => (i === a.place ? (old[i] ?? 0) + 1 : old[i])))
              go(1)
            } else go(3)
            if (a.pic) setAlbums((old) => [a, ...old])
          }}
        />
      )}
    </section>
  )
}
function Finder({ items }: { items: { label: string; pic: string; open: () => void }[] }) {
  const t = useUiTranslation()
  const [q, set] = useState('')
  return (
    <>
      <input
        autoFocus
        className={field}
        value={q}
        onChange={(e) => set(e.target.value)}
        placeholder={t('profile.previewSearch')}
      />
      <div className="grid max-h-[55vh] gap-2 overflow-auto">
        {items
          .filter((a) => matches(a.label, q))
          .map((a, i) => (
            <button
              key={i}
              onClick={a.open}
              className="flex cursor-pointer items-center gap-3 rounded-xl border-0 bg-muted p-2 text-start text-foreground"
            >
              <Art pic={a.pic} className="size-12 rounded-lg object-cover" />
              {a.label}
            </button>
          ))}
      </div>
    </>
  )
}
