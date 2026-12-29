import { useId, type ReactNode } from 'react'
import { Globe2, ImagePlus, MapPin, Plus } from 'lucide-react'
import { formatUiDate, formatUiNumber, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import UserAvatar from '@/shared/ui/UserAvatar'
import { findCountryStamp, findPassportDesign } from '../utils/passportDesigns'
import {
  FOIL_GRADIENTS,
  PASSPORT_MATERIALS,
  type PassportFoil,
  type PassportMaterial,
  type PassportPhoto,
  type PassportPhotoSlot,
  type PassportStickerPlacement,
} from '../utils/passportAppearance'

export { PASSPORT_MATERIALS, type PassportMaterial }

export type PassportVisit = { code: string; label: string; firstVisitedAt: string; world: boolean }

const MARK = 'M71 24C62 17 48 15 34 19C19 23 15 40 27 47C39 54 61 50 66 63C71 75 51 83 34 77C26 74 21 71 17 67'

export function PassportPaper({ className, children }: { className?: string; children?: ReactNode }) {
  return <div className={cn('absolute inset-0 flex flex-col overflow-hidden p-6 text-slate-900 in-data-[side=left]:rounded-l-ui-lg in-data-[side=right]:rounded-r-ui-lg', className ?? 'bg-slate-50')}>
    {children}
    <div aria-hidden="true" className="pointer-events-none absolute inset-y-0 w-8 from-slate-950/20 to-transparent in-data-[side=left]:right-0 in-data-[side=left]:bg-linear-to-l in-data-[side=right]:left-0 in-data-[side=right]:bg-linear-to-r" />
  </div>
}

function CoverSurface({ material }: { material: PassportMaterial }) {
  const id = useId()
  if (material === 'fabric') return <div aria-hidden="true" className="absolute inset-0 bg-[repeating-linear-gradient(0deg,rgb(255_255_255/.16)_0_1px,transparent_1px_3px),repeating-linear-gradient(90deg,rgb(2_6_23/.34)_0_1px,transparent_1px_3px)]" />
  if (material === 'plastic') return null
  return <svg aria-hidden="true" className="absolute inset-0 size-full opacity-35 mix-blend-soft-light">
    <filter id={id}><feTurbulence type="fractalNoise" baseFrequency=".16" numOctaves="3" /><feDiffuseLighting surfaceScale="2.4" lightingColor="#fff"><feDistantLight azimuth="225" elevation="48" /></feDiffuseLighting></filter>
    <rect width="100%" height="100%" filter={`url(#${id})`} />
  </svg>
}

/** What both covers share. The picture runs around the spine, so the back mirrors it. */
function CoverBase({ left, material, image, children }: { left?: boolean; material: PassportMaterial; image?: string; children: ReactNode }) {
  return <div className={cn('absolute inset-0 overflow-hidden bg-(--cover) text-white', left ? 'rounded-l-ui-lg' : 'rounded-r-ui-lg')}>
    {image && <>
      <img src={image} alt="" draggable={false} className={cn('absolute inset-0 size-full object-cover', left && '-scale-x-100')} />
      <div className="absolute inset-0 bg-[linear-gradient(color-mix(in_srgb,var(--cover)_88%,transparent),color-mix(in_srgb,var(--cover)_40%,transparent),color-mix(in_srgb,var(--cover)_88%,transparent))]" />
    </>}
    <CoverSurface material={material} />
    <div aria-hidden="true" className={cn('absolute inset-y-0 w-px bg-slate-950/40 shadow-[1px_0_0_rgb(255_255_255/.14)]', left ? 'right-5' : 'left-5')} />
    {children}
  </div>
}

/** The inner side of a cover board. It stays empty: everything written is on paper. */
export function CoverLining() {
  return <PassportPaper className="bg-(--cover-edge)" />
}

/** Renders user-placed custom stickers on either the front cover or identity page. */
export function PassportStickerLayer({ stickers }: { stickers?: PassportStickerPlacement[] }) {
  if (!stickers?.length) return null
  return (
    <div aria-hidden="true" className="pointer-events-none absolute inset-0 overflow-hidden">
      {stickers.map(st => (
        <img
          key={st.id}
          src={st.url}
          alt=""
          draggable={false}
          className="absolute size-[26%] -translate-x-1/2 -translate-y-1/2 select-none object-contain drop-shadow-md"
          style={{
            left: `${st.x}%`,
            top: `${st.y}%`,
            transform: `translate(-50%, -50%) scale(${st.scale}) rotate(${st.rotate}deg)`,
          }}
        />
      ))}
    </div>
  )
}

function FoilMark({ foil = 'sky' }: { foil?: PassportFoil }) {
  const id = useId()
  return <svg aria-hidden="true" viewBox="0 0 96 96" className="size-full">
    <defs>
      <pattern id={id} width="2.6" height="2.6" patternUnits="userSpaceOnUse"><circle cx="1.3" cy="1.3" r="1" fill="#fff" /></pattern>
      <mask id={`${id}-mask`}><path d={MARK} stroke={`url(#${id})`} strokeWidth="19" strokeLinecap="round" fill="none" /></mask>
    </defs>
    <foreignObject width="96" height="96" mask={`url(#${id}-mask)`}>
      <div className={cn('size-full', FOIL_GRADIENTS[foil])} />
    </foreignObject>
  </svg>
}

export function PassportCover({ username, material, image, foil = 'sky' }: {
  username: string
  material: PassportMaterial
  image?: string
  foil?: PassportFoil
}) {
  const t = useUiTranslation()
  return <CoverBase material={material} image={image}>
    <div aria-hidden="true" className="pointer-events-none absolute inset-y-4 left-7 right-4 rounded-ui-md border border-amber-200/40" />
    <div className="absolute inset-0 flex flex-col items-center justify-between py-[9%] pl-5">
      <div className="flex flex-col items-center gap-1 px-4 text-center">
        <span className="text-ui-fine font-semibold uppercase tracking-[0.26em] text-white/80">Sovo Digital</span>
        <strong className="text-2xl font-bold uppercase leading-tight tracking-wide">{t('profile.travelCard')}</strong>
      </div>
      <div className="relative grid w-[58%] place-items-center">
        <div aria-hidden="true" className="pointer-events-none absolute aspect-square w-[112%] rounded-full border border-dashed border-amber-200/45" />
        <FoilMark foil={foil} />
      </div>
      <div className="flex max-w-[84%] flex-col items-center gap-1 text-center">
        <span className="max-w-full truncate text-ui-caption font-semibold uppercase tracking-widest">{username}</span>
      </div>
    </div>
  </CoverBase>
}

export function PassportBack({ material, image }: { material: PassportMaterial; image?: string }) {
  return <CoverBase left material={material} image={image}>
    <svg aria-hidden="true" viewBox="0 0 96 96" className={cn('absolute left-[36%] top-[40%] w-1/5', image ? 'text-white/40' : 'text-blue-950/50')}><path d={MARK} stroke="currentColor" strokeWidth="19" strokeLinecap="round" fill="none" /></svg>
  </CoverBase>
}

export function IdentityPage({ username, provinces, countries, visibility, tagline = '', stickers }: {
  username: string
  provinces: string
  countries: string
  visibility: string
  tagline?: string
  stickers?: PassportStickerPlacement[]
}) {
  const t = useUiTranslation()
  const code = username.toUpperCase().replace(/[^A-Z0-9]/g, '<')
  return <><PassportPaper className="bg-[linear-gradient(180deg,#f8fafc_0%,#eef2ff_100%)]">
    <div className="mb-3 flex items-center justify-between border-b border-slate-200/90 pb-2 text-ui-micro font-bold uppercase tracking-[0.2em] text-indigo-700">
      <span>Sovo Passport</span>
      <span>VN</span>
    </div>
    <div className="flex items-start gap-3.5">
      <div className="grid aspect-[4/5] w-[42%] shrink-0 place-items-center overflow-hidden rounded-ui-sm border border-solid border-indigo-200 bg-indigo-50/80 shadow-[4px_4px_0_var(--color-indigo-400)]"><UserAvatar name={username} username={username} size="xl" storyStatus="none" /></div>
      <dl className="m-0 grid min-w-0 flex-1 gap-2.5 text-ui-caption text-slate-600">
        {([['profile.visitedProvinces', provinces], ['profile.visitedCountries', countries]] as const).map(([key, value]) => (
          <div key={key} className="rounded-ui-md border border-slate-200/80 bg-white/80 px-2.5 py-2">
            <dt className="truncate">{t(key)}</dt>
            <dd className="m-0 text-ui-section font-bold tabular-nums text-slate-900">{value}</dd>
          </div>
        ))}
      </dl>
    </div>
    <strong className="mt-4 line-clamp-2 text-2xl font-bold leading-tight text-indigo-800 wrap-anywhere">{username}</strong>
    <span className="mt-1 inline-flex w-fit items-center rounded-full bg-indigo-100/80 px-2.5 py-0.5 text-ui-caption font-medium text-indigo-800">{t('profile.passportVisibility')}: {visibility}</span>
    {tagline && <p className="m-0 mt-2.5 line-clamp-4 max-w-[74%] border-l-2 border-indigo-400/70 pl-2.5 text-ui-caption leading-relaxed text-slate-700 wrap-break-word">{tagline}</p>}
    <div aria-hidden="true" className="mt-auto overflow-hidden whitespace-nowrap border-t border-dashed border-slate-300 pt-2 font-mono text-ui-caption leading-relaxed text-slate-500">{`P<SOVO<<${code}`.padEnd(44, '<')}<br />{code.padEnd(44, '<')}</div>
    <PassportStickerLayer stickers={stickers} />
  </PassportPaper><PassportSticker name={username} /></>
}

/** A full-colour page with one large number. */
export function NumberPage({ tone, value, caption, stickers }: { tone: string; value: string; caption: string; stickers?: PassportStickerPlacement[] }) {
  return <PassportPaper className={tone}>
    <strong className="text-[calc(var(--page-w)*.42)] font-bold leading-none tracking-tighter tabular-nums">{value}</strong>
    <span className="mt-3 text-ui-section font-semibold">{caption}</span>
    <PassportStickerLayer stickers={stickers} />
  </PassportPaper>
}

const INKS = ['text-blue-700', 'text-rose-700', 'text-emerald-700', 'text-violet-700']
const TILTS = ['-rotate-6', 'rotate-3', '-rotate-3', 'rotate-6']

/** The name sticker sticks out of its page. Its plain back shows once the page is turned. */
export function PassportSticker({ name, back }: { name: string; back?: boolean }) {
  const t = useUiTranslation()
  return <div aria-hidden="true" className={cn('absolute bottom-[18%] w-[46%] overflow-hidden rounded-ui-sm border-2 border-solid border-white pb-1.5 text-center shadow-md', back ? '-left-5 rotate-[7deg] bg-slate-100' : '-right-5 rotate-[-7deg] bg-rose-500')}>
    <div className={back ? 'invisible' : undefined}>
      <span className="block py-1 text-ui-caption font-bold text-white">{t('profile.passportHello')}</span>
      <strong className="block truncate bg-white px-2 py-2 text-ui-subtitle italic text-slate-900">{name}</strong>
    </div>
  </div>
}

export function StampPage({ title, visits, start, onSelect, onAdd, note }: {
  title: string; visits: PassportVisit[]; start: number
  onSelect: (visit: PassportVisit) => void; onAdd?: () => void; note?: string
}) {
  const t = useUiTranslation(), locale = useUiLocale()
  const date = (value: string) => Number.isFinite(Date.parse(value)) ? formatUiDate(value, locale, { dateStyle: 'medium', timeZone: 'UTC' }) : ''
  return <PassportPaper>
    <h3 className="m-0 text-ui-section font-bold">{title}</h3>
    {!visits.length && <p className="m-0 mt-1 text-ui-label text-slate-600">{note ?? t('profile.passportEmpty')}</p>}
    <div className="mt-3 grid min-h-0 flex-1 grid-cols-2 grid-rows-3 gap-2">
      {visits.map((visit, i) => {
        const stamp = visit.world ? findCountryStamp(visit.code) : findPassportDesign(visit.code)?.stamp
        const day = <time dateTime={visit.firstVisitedAt} className="whitespace-nowrap text-ui-caption">{date(visit.firstVisitedAt)}</time>
        // The place name is part of the drawing, which takes the ink colour through a mask.
        if (stamp) return <button type="button" key={visit.code} onClick={() => onSelect(visit)}
          className={cn('grid min-h-0 min-w-0 cursor-pointer grid-rows-[minmax(0,1fr)_auto] justify-items-center rounded-ui-sm border-0 bg-transparent p-0 focus-visible:outline-2 focus-visible:outline-current', INKS[(start + i) % 4], TILTS[(start + i) % 4])}>
          <span aria-hidden="true" className="size-full bg-current mask-contain mask-center mask-no-repeat" style={{ maskImage: `url("${stamp}")` }} />
          <span className="sr-only">{visit.label}</span>
          {day}
        </button>
        return <button type="button" key={visit.code} onClick={() => onSelect(visit)}
          className={cn('grid min-h-0 min-w-0 cursor-pointer place-content-center justify-items-center gap-0.5 overflow-hidden border-2 bg-transparent p-1 text-center focus-visible:outline-2 focus-visible:outline-current',
            (start + i) % 3 === 1 ? 'aspect-square h-full justify-self-center rounded-full border-double border-current' : 'rounded-ui-sm border-solid border-current', INKS[(start + i) % 4], TILTS[(start + i) % 4])}>
          {visit.world ? <Globe2 size={18} /> : <MapPin size={18} />}
          <strong className="line-clamp-2 max-w-full text-ui-label leading-tight">{visit.label}</strong>
          {day}
        </button>
      })}
      {onAdd && <button type="button" onClick={onAdd} className="grid min-h-0 cursor-pointer place-content-center justify-items-center gap-1 rounded-ui-sm border-2 border-dashed border-slate-300 bg-transparent p-1 text-slate-600 hover:border-blue-600 hover:text-blue-700"><Plus size={20} /><span className="text-ui-caption">{t('profile.travelCheckIn')}</span></button>}
    </div>
    {visits.length > 0 && note && <p className="m-0 mt-2 text-ui-caption text-slate-600">{note}</p>}
  </PassportPaper>
}

export function formatCount(value: number | null | undefined, locale: string) {
  return value == null ? '—' : formatUiNumber(value, locale)
}

const PHOTO_SLOTS: readonly PassportPhotoSlot[] = [1, 2, 3, 4]
const PHOTO_TILTS = ['-rotate-2', 'rotate-2', 'rotate-1', '-rotate-1'] as const

/** A warm paper page with a 2×2 Polaroid grid where users attach up to 4 travel photos. */
export function MemoriesPage({ photos, canEdit, onSelectSlot }: {
  photos: PassportPhoto[]
  canEdit: boolean
  onSelectSlot?: (slot: PassportPhotoSlot) => void
}) {
  const t = useUiTranslation()
  const bySlot = new Map(photos.map(item => [item.slot, item]))
  return <PassportPaper className="bg-[linear-gradient(180deg,#fdfcf8_0%,#f3efe6_100%)]">
    <div className="mb-1 flex items-center justify-between text-ui-micro font-bold uppercase tracking-[0.2em] text-indigo-700">
      <span>Sovo Moments</span>
      <span className="tabular-nums">{photos.length} / {PHOTO_SLOTS.length}</span>
    </div>
    <h3 className="m-0 text-ui-section font-bold leading-tight text-slate-900">{t('profile.passportPhotosTitle')}</h3>
    {!canEdit && !photos.length && <p className="m-0 mt-1 text-ui-label text-slate-600">{t('profile.passportPhotosEmpty')}</p>}
    <div className="mt-3 grid min-h-0 flex-1 grid-cols-2 grid-rows-2 gap-3">
      {PHOTO_SLOTS.map((slot, index) => {
        const photo = bySlot.get(slot)
        const tilt = PHOTO_TILTS[index]
        if (photo) {
          const hasCaption = photo.caption.length > 0
          const content = <>
            <div className="relative min-h-0 w-full flex-1 overflow-hidden rounded-xs bg-slate-200">
              <img src={photo.url} alt={photo.caption || t('profile.passportPhotoSlot', { slot })} draggable={false} className="size-full object-cover" />
            </div>
            {hasCaption && (
              <span className="line-clamp-1 h-5 pt-1 text-center text-ui-micro font-medium text-slate-700">{photo.caption}</span>
            )}
          </>
          const frameClass = cn(
            'flex min-h-0 min-w-0 flex-col rounded-ui-sm border border-solid border-slate-200/90 bg-white shadow-sm',
            hasCaption ? 'p-1.5 pb-1' : 'p-1',
            tilt,
          )
          if (canEdit && onSelectSlot) {
            return <button key={slot} type="button" onClick={() => onSelectSlot(slot)}
              aria-label={t('profile.passportPhotoReplace')}
              className={cn(frameClass, 'cursor-pointer transition-transform hover:scale-[1.02] focus-visible:outline-2 focus-visible:outline-primary')}>
              {content}
            </button>
          }
          return <figure key={slot} className={cn('m-0', frameClass)}>
            {content}
          </figure>
        }
        if (!canEdit || !onSelectSlot) {
          return <div key={slot} aria-hidden="true" className={cn('min-h-0 min-w-0 rounded-ui-sm border border-dashed border-slate-300/70 bg-white/40', tilt)} />
        }
        return <button key={slot} type="button" onClick={() => onSelectSlot(slot)}
          aria-label={t('profile.passportPhotoSlot', { slot })}
          className={cn('grid min-h-0 min-w-0 cursor-pointer place-content-center justify-items-center gap-1 rounded-ui-sm border-2 border-dashed border-slate-300 bg-white/60 p-2 text-slate-600 transition-colors hover:border-indigo-500 hover:bg-indigo-50/70 hover:text-indigo-700 focus-visible:outline-2 focus-visible:outline-primary', tilt)}>
          <ImagePlus size={20} aria-hidden="true" />
          <span className="text-ui-caption font-medium">{t('profile.passportPhotoAdd')}</span>
        </button>
      })}
    </div>
  </PassportPaper>
}

/** Plain sheet with a pale mark, used as the back of single pages and to fill the last spread. */
export function BlankPage() {
  return <PassportPaper>
    <svg aria-hidden="true" viewBox="0 0 96 96" className="m-auto w-2/5 text-slate-200"><path d={MARK} stroke="currentColor" strokeWidth="19" strokeLinecap="round" fill="none" /></svg>
  </PassportPaper>
}
