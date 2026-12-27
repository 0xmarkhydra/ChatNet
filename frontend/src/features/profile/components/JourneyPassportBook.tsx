import { useEffect, useRef, useState, type CSSProperties } from 'react'
import { ImagePlus, Globe2, MapPin, MapPinPlus, Trash2 } from 'lucide-react'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import type { MediaAttachment } from '@/shared/utils/media'
import type { ProfileRequest } from '../api/profile'
import { deletePassportPhoto, savePassportAppearance, savePassportPhoto } from '../api/travelPassport'
import { uploadStagePhotos } from '../api/travelResources'
import type { TravelPassportState } from '../hooks/useTravelPassport'
import {
  DEFAULT_PASSPORT_APPEARANCE,
  MAX_PASSPORT_PHOTO_CAPTION,
  parsePassportAppearance,
  type PassportAppearance,
  type PassportPhoto,
  type PassportPhotoSlot,
} from '../utils/passportAppearance'
import { coverColours, findPassportDesign } from '../utils/passportDesigns'
import { journeyEvents } from './JourneyHighlights'
import PassportBook3D from './PassportBook3D'
import PassportDesignPicker from './PassportDesignPicker'
import { BlankPage, CoverLining, formatCount, IdentityPage, MemoriesPage, NumberPage, PASSPORT_MATERIALS, PassportBack, PassportCover, PassportPaper, PassportSticker, StampPage, type PassportMaterial } from './PassportPages'

const PER_PAGE = 6
const GLOSS = { leather: { strength: 0.34, radius: 0.95 }, fabric: { strength: 0.1, radius: 1.2 }, plastic: { strength: 0.72, radius: 0.6 } }
const MATERIAL_KEY = 'chatnet-passport-material'
const DESIGN_KEY = 'chatnet-passport-design'
const APPEARANCE_KEY = 'chatnet-passport-appearance'
const MATERIAL_KEYS = { leather: 'profile.passportLeather', fabric: 'profile.passportFabric', plastic: 'profile.passportPlastic' } as const

function saved(key: string) {
  try { return localStorage.getItem(key) } catch { return null }
}
function save(key: string, value: string | null) {
  try {
    if (value) localStorage.setItem(key, value)
    else localStorage.removeItem(key)
  } catch { /* optional */ }
}

function initialAppearance(remote?: PassportAppearance | null): PassportAppearance {
  if (remote) return remote
  const stored = saved(APPEARANCE_KEY)
  if (stored) {
    try {
      const parsed = parsePassportAppearance(JSON.parse(stored))
      if (parsed) return parsed
    } catch { /* fallback to legacy keys */ }
  }
  const designId = findPassportDesign(saved(DESIGN_KEY))?.id ?? null
  const material = PASSPORT_MATERIALS.find(option => option === saved(MATERIAL_KEY)) ?? 'leather'
  return { ...DEFAULT_PASSPORT_APPEARANCE, designId, material }
}

export default function JourneyPassportBook({ passport, username, request, upload, onCheckIn, onPlaces }: {
  passport: TravelPassportState
  username: string
  request?: ProfileRequest
  upload?: (files: File[]) => Promise<MediaAttachment[]>
  onCheckIn: () => void
  onPlaces: () => void
}) {
  const t = useUiTranslation(), locale = useUiLocale()
  const [selected, setSelected] = useState<string | null>(null)
  const [appearance, setAppearance] = useState<PassportAppearance>(() => initialAppearance(passport.data?.appearance))
  const [photoOverrides, setPhotoOverrides] = useState<PassportPhoto[] | null>(null)
  const photos = photoOverrides ?? passport.data?.photos ?? []
  const [editingSlot, setEditingSlot] = useState<PassportPhotoSlot | null>(null)
  const [photoCaption, setPhotoCaption] = useState('')
  const [photoBusy, setPhotoBusy] = useState(false)
  const [photoError, setPhotoError] = useState<string | null>(null)
  const fileInputRef = useRef<HTMLInputElement | null>(null)
  const canEdit = passport.data?.isOwner !== false
  const saveTimer = useRef<number | null>(null)
  useEffect(() => () => { if (saveTimer.current !== null) window.clearTimeout(saveTimer.current) }, [])

  const openPhotoSlot = (slot: PassportPhotoSlot) => {
    const existing = photos.find(item => item.slot === slot)
    setEditingSlot(slot)
    setPhotoCaption(existing?.caption ?? '')
    setPhotoError(null)
  }

  const handlePhotoFile = async (file: File | undefined) => {
    if (!file || !editingSlot || !request || !canEdit) return
    setPhotoBusy(true)
    setPhotoError(null)
    try {
      const uploader = upload ?? (files => uploadStagePhotos(request, files))
      const uploaded = await uploader([file])
      const image = uploaded.find(item => item.kind === 'image')
      if (!image) throw new Error('Invalid photo upload')
      const savedPhoto = await savePassportPhoto(request, editingSlot, image, photoCaption, AbortSignal.timeout(30000))
      setPhotoOverrides(prev => [...(prev ?? passport.data?.photos ?? []).filter(item => item.slot !== editingSlot), savedPhoto].sort((a, b) => a.slot - b.slot))
      setEditingSlot(null)
    } catch {
      setPhotoError(t('profile.passportPhotoSaveError'))
    } finally {
      setPhotoBusy(false)
    }
  }

  const handleRemovePhoto = async () => {
    if (!editingSlot || !request || !canEdit) return
    setPhotoBusy(true)
    setPhotoError(null)
    try {
      await deletePassportPhoto(request, editingSlot, AbortSignal.timeout(15000))
      setPhotoOverrides(prev => (prev ?? passport.data?.photos ?? []).filter(item => item.slot !== editingSlot))
      setEditingSlot(null)
    } catch {
      setPhotoError(t('profile.passportPhotoSaveError'))
    } finally {
      setPhotoBusy(false)
    }
  }

  const updateAppearance = (next: PassportAppearance) => {
    setAppearance(next)
    save(MATERIAL_KEY, next.material)
    save(DESIGN_KEY, next.designId)
    save(APPEARANCE_KEY, JSON.stringify(next))
    if (!request || !canEdit) return
    if (saveTimer.current !== null) window.clearTimeout(saveTimer.current)
    saveTimer.current = window.setTimeout(() => {
      const controller = new AbortController()
      void savePassportAppearance(request, next, controller.signal).catch(() => { /* Keep optimistic local preview when offline. */ })
    }, 350)
  }
  const material = appearance.material
  const design = findPassportDesign(appearance.designId)
  const identityStickers = appearance.stickers.filter(st => st.target === 'identity')
  const provinceStickers = appearance.stickers.filter(st => st.target === 'provinces')
  const countryStickers = appearance.stickers.filter(st => st.target === 'countries')
  const choose = (option: PassportMaterial) => updateAppearance({ ...appearance, material: option })
  const data = passport.data
  const events = journeyEvents(passport, locale)
  const domestic = events.filter(v => !v.world)
  const international = events.filter(v => v.world)
  const abroad = international.filter(v => v.code !== "VN")
  const active = events.find(v => (v.world ? 'world:' : 'vn:') + v.code === selected)
  const date = (value: string) => Number.isFinite(Date.parse(value)) ? formatUiDate(value, locale, { dateStyle: 'medium', timeZone: 'UTC' }) : ''
  const ready = data?.geographyStatus === 'ready'
  const note = ready ? undefined : t(data?.geographyStatus === 'partial' ? 'profile.travelPartial' : 'profile.travelUnavailable')
  const provinces = formatCount(data?.provincesVisited, locale)
  const countries = formatCount(data?.countriesCount, locale)
  const visibility = t(data?.visibility === 'details' ? 'profile.passportDetails' : data?.visibility === 'counts' ? 'profile.passportCounts' : 'profile.passportPrivate')

  const pages: React.ReactNode[] = []
  const stamps = (key: 'profile.travelMapVietnam' | 'profile.travelMapWorld', visits: typeof events) => {
    // The check-in tile takes the first free place.
    const count = Math.max(1, Math.ceil((visits.length + (ready ? 1 : 0)) / PER_PAGE))
    for (let i = 0; i < count; i++) {
      const start = i * PER_PAGE
      pages.push(<StampPage key={key + i} title={t(key)} start={start} visits={visits.slice(start, start + PER_PAGE)}
        onSelect={v => setSelected((v.world ? 'world:' : 'vn:') + v.code)} onAdd={ready && i === count - 1 ? onCheckIn : undefined}
        note={i ? undefined : note} />)
    }
  }
  pages.push(<IdentityPage key="identity" username={username} countries={countries} visibility={visibility}
    provinces={`${provinces} / ${formatCount(data?.provincesTotal, locale)}`} tagline={appearance.tagline} stickers={identityStickers} />)
  stamps('profile.travelMapVietnam', domestic)
  pages.push(<NumberPage key="provinces" tone="bg-rose-400" value={provinces} caption={t('profile.visitedProvinces')} stickers={provinceStickers} />)
  pages.push(<NumberPage key="countries" tone="bg-amber-400" value={countries} caption={t('profile.visitedCountries')} stickers={countryStickers} />)
  stamps('profile.travelMapWorld', international)
  if (canEdit || photos.length > 0) {
    pages.push(<MemoriesPage key="memories" photos={photos} canEdit={canEdit && Boolean(request)} onSelectSlot={openPhotoSlot} />)
  }
  const actions = <>
    <Button size="lg" className="w-full bg-white text-blue-800 hover:bg-blue-50" onClick={onCheckIn}><MapPinPlus />{t('profile.travelCheckIn')}</Button>
    <Button size="lg" variant="outline" className="w-full border-white/50 bg-transparent text-white hover:bg-white/15 hover:text-white" onClick={onPlaces}><Globe2 />{t('profile.footprint')}</Button>
  </>
  // The last page always faces the back cover: the book adds a blank page before it when needed.
  pages.push(<PassportPaper key="next" className="bg-blue-700 text-white">
    <strong className="text-[2rem] font-bold leading-tight">{t('profile.passportWhereNext')}</strong>
    <div className="mt-auto grid gap-3">{actions}</div>
  </PassportPaper>)

  return <section style={coverColours(design) as CSSProperties} className="grid min-w-0 grid-cols-1 gap-4">
    <PassportBook3D pages={pages} label={t('profile.travelCard')}
      covers={{
        front: <PassportCover username={username} material={material} image={design?.image} foil={appearance.foil} />,
        back: <PassportBack material={material} image={design?.image} />,
        lining: <CoverLining />,
      }}
      tab={{ front: <PassportSticker name={username} />, back: <PassportSticker name={username} back /> }}
      gloss={GLOSS[material]} blank={<BlankPage />} />
    {canEdit && <div className="flex flex-wrap items-center justify-center gap-x-6 gap-y-2">
      <PassportDesignPicker
        design={design}
        appearance={appearance}
        onChange={id => updateAppearance({ ...appearance, designId: id })}
        onAppearanceChange={updateAppearance}
      />
      <div role="group" aria-label={t('profile.passportMaterial')} className="flex flex-wrap items-center justify-center gap-2">
        <span className="text-ui-label font-semibold">{t('profile.passportMaterial')}</span>
        {PASSPORT_MATERIALS.map(option => <Button key={option} variant={option === material ? 'default' : 'outline'} aria-pressed={option === material} onClick={() => choose(option)}>{t(MATERIAL_KEYS[option])}</Button>)}
      </div>
    </div>}
    {abroad.length > 0 && <div className="grid gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h3 className="m-0 text-ui-section font-bold">{t('profile.travelAbroad')}</h3>
        <Button variant="ghost" className="text-primary" onClick={onPlaces}>{t('profile.travelViewAll')}</Button>
      </div>
      <div className="grid gap-3 @badges-trio:grid-cols-3">
        {abroad.slice(0,3).map(v=><button type="button" key={v.code} onClick={()=>setSelected('world:'+v.code)}
          className="flex min-w-0 cursor-pointer items-center gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-4 text-start text-foreground hover:border-primary">
          <span className="grid size-14 shrink-0 -rotate-6 place-items-center rounded-full border-2 border-dashed border-primary/40 bg-accent font-bold text-primary">{v.code}</span>
          <span className="grid min-w-0 gap-1"><strong className="truncate text-ui-body">{v.label}</strong><time className="text-ui-caption text-muted-foreground" dateTime={v.firstVisitedAt}>{date(v.firstVisitedAt)}</time></span>
        </button>)}
      </div>
    </div>}
    <Dialog open={Boolean(active)} onOpenChange={open=>{if(!open)setSelected(null)}}>
      {active&&<DialogContent><DialogTitle>{active.label}</DialogTitle><p>{t('profile.travelFirstRecorded',{date:date(active.firstVisitedAt)})}</p><Button onClick={()=>{setSelected(null);onPlaces()}}><MapPin/>{t('profile.travelPlaces')}</Button></DialogContent>}
    </Dialog>
    <Dialog open={editingSlot !== null} onOpenChange={open => { if (!open && !photoBusy) setEditingSlot(null) }}>
      {editingSlot !== null && (
        <DialogContent className="grid max-w-sm gap-3 p-5">
          <DialogTitle>{t('profile.passportPhotoSlot', { slot: editingSlot })}</DialogTitle>
          {(() => {
            const current = photos.find(item => item.slot === editingSlot)
            return current ? (
              <div className="aspect-[4/3] w-full overflow-hidden rounded-ui-lg border border-border bg-muted">
                <img src={current.url} alt={current.caption || t('profile.passportPhotoSlot', { slot: editingSlot })} className="size-full object-cover" />
              </div>
            ) : (
              <div className="grid aspect-[4/3] w-full place-items-center rounded-ui-lg border-2 border-dashed border-border bg-muted/40 text-muted-foreground">
                <ImagePlus size={28} aria-hidden="true" />
              </div>
            )
          })()}
          <label className="grid gap-1.5 text-ui-label font-semibold text-foreground">
            <span>{t('profile.passportPhotoCaption')}</span>
            <input
              type="text"
              value={photoCaption}
              maxLength={MAX_PASSPORT_PHOTO_CAPTION}
              disabled={photoBusy}
              placeholder={t('profile.passportPhotoCaptionPlaceholder')}
              onChange={event => setPhotoCaption(event.target.value.slice(0, MAX_PASSPORT_PHOTO_CAPTION))}
              className="min-h-control-touch w-full rounded-ui-md border border-border bg-card px-3 text-ui-body font-normal text-foreground"
            />
          </label>
          {photoError && <p role="alert" className="m-0 text-ui-caption text-destructive">{photoError}</p>}
          <input
            ref={fileInputRef}
            type="file"
            accept="image/*"
            className="sr-only"
            disabled={photoBusy}
            onChange={event => {
              const file = event.target.files?.[0]
              event.target.value = ''
              void handlePhotoFile(file)
            }}
          />
          <div className="flex flex-wrap gap-2">
            <Button type="button" className="flex-1" disabled={photoBusy} onClick={() => fileInputRef.current?.click()}>
              <ImagePlus size={16} aria-hidden="true" />
              {photos.some(item => item.slot === editingSlot) ? t('profile.passportPhotoReplace') : t('profile.passportPhotoAdd')}
            </Button>
            {photos.some(item => item.slot === editingSlot) && (
              <Button type="button" variant="outline" disabled={photoBusy} onClick={() => void handleRemovePhoto()}>
                <Trash2 size={16} aria-hidden="true" />
                {t('profile.passportPhotoRemove')}
              </Button>
            )}
          </div>
        </DialogContent>
      )}
    </Dialog>
  </section>
}
