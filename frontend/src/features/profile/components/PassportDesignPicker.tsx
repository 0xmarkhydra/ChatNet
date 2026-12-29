import { useState } from 'react'
import { Check, Palette, Sparkles, Sticker } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import {
  DEFAULT_PASSPORT_APPEARANCE,
  FOIL_SWATCH,
  MAX_PASSPORT_TAGLINE,
  PASSPORT_FOILS,
  type PassportAppearance,
} from '../utils/passportAppearance'
import { PASSPORT_DESIGNS, PASSPORT_REGIONS, type PassportDesign, type PassportRegion } from '../utils/passportDesigns'
import PassportStickerEditor from './PassportStickerEditor'

const REGION_KEYS = { all: 'common.all', north: 'profile.passportNorth', central: 'profile.passportCentral', south: 'profile.passportSouth' } as const
const FOIL_KEYS = {
  sky: 'profile.passportFoilSky',
  gold: 'profile.passportFoilGold',
  rose: 'profile.passportFoilRose',
  emerald: 'profile.passportFoilEmerald',
} as const
type StudioTab = 'covers' | 'style' | 'stickers'

function DesignCard({ name, detail, code, image, accent, selected, onSelect }: {
  name: string; detail: string; code: string; image?: string; accent?: string; selected: boolean; onSelect: () => void
}) {
  return <button type="button" aria-pressed={selected} onClick={onSelect}
    className={cn('relative h-28 min-w-0 cursor-pointer overflow-hidden rounded-ui-lg border-2 border-solid bg-blue-800 bg-clip-padding p-0 text-start text-white focus-visible:outline-3 focus-visible:outline-offset-2 focus-visible:outline-primary', selected ? 'border-primary' : 'border-transparent')}>
    {image && <img src={image} alt="" loading="lazy" className="absolute inset-0 size-full object-cover" />}
    <span className="absolute inset-0 bg-linear-to-b from-slate-950/10 to-slate-950/80" />
    <span style={{ color: accent }} className="absolute left-2 top-2 rounded-full bg-slate-950/50 px-2 text-ui-caption font-bold">{code}</span>
    {selected && <span className="absolute right-2 top-2 grid size-6 place-items-center rounded-full bg-primary text-primary-foreground"><Check size={14} /></span>}
    <span className="absolute inset-x-2.5 bottom-2 grid"><strong className="truncate text-ui-label">{name}</strong><span className="truncate text-ui-caption text-white/80">{detail}</span></span>
  </button>
}

/** Digital passport studio: covers, metallic foil, tagline, and custom sticker placements. */
export default function PassportDesignPicker({ design, onChange, appearance, onAppearanceChange }: {
  design: PassportDesign | undefined
  onChange: (id: string | null) => void
  appearance?: PassportAppearance
  onAppearanceChange?: (next: PassportAppearance) => void
}) {
  const t = useUiTranslation()
  const [open, setOpen] = useState(false)
  const [tab, setTab] = useState<StudioTab>('covers')
  const [region, setRegion] = useState<'all' | PassportRegion>('all')
  const activeAppearance = appearance ?? { ...DEFAULT_PASSPORT_APPEARANCE, designId: design?.id ?? null }
  const choose = (id: string | null) => {
    onChange(id)
    setOpen(false)
  }
  return <Dialog open={open} onOpenChange={setOpen}>
    <DialogTrigger asChild><Button variant="outline"><Palette />{t('profile.passportDesign')}</Button></DialogTrigger>
    <DialogContent className="flex max-h-[90dvh] max-w-2xl flex-col gap-3 p-5">
      <DialogTitle className="pe-7">{t('profile.passportDesign')}</DialogTitle>
      <DialogDescription className="m-0">{t('profile.passportDesignCount', { count: PASSPORT_DESIGNS.length })}</DialogDescription>
      {onAppearanceChange && (
        <div role="tablist" aria-label={t('profile.passportDesign')} className="flex flex-wrap gap-2">
          <Button type="button" role="tab" aria-selected={tab === 'covers'} variant={tab === 'covers' ? 'default' : 'outline'} onClick={() => setTab('covers')}>
            <Palette size={15} aria-hidden="true" />{t('profile.passportStudioCovers')}
          </Button>
          <Button type="button" role="tab" aria-selected={tab === 'style'} variant={tab === 'style' ? 'default' : 'outline'} onClick={() => setTab('style')}>
            <Sparkles size={15} aria-hidden="true" />{t('profile.passportStudioStyle')}
          </Button>
          <Button type="button" role="tab" aria-selected={tab === 'stickers'} variant={tab === 'stickers' ? 'default' : 'outline'} onClick={() => setTab('stickers')}>
            <Sticker size={15} aria-hidden="true" />{t('profile.passportStickers')} ({activeAppearance.stickers.length})
          </Button>
        </div>
      )}
      {tab === 'covers' && <>
        <div className="flex flex-wrap gap-2">
          {(['all', ...PASSPORT_REGIONS] as const).map(option => <Button key={option} variant={option === region ? 'default' : 'outline'} aria-pressed={option === region} onClick={() => setRegion(option)}>{t(REGION_KEYS[option])}</Button>)}
        </div>
        <div className="grid min-h-0 grid-cols-2 gap-2.5 overflow-y-auto overscroll-contain p-1 sm:grid-cols-3">
          <DesignCard name={t('profile.passportDesignDefault')} detail={t('profile.travelCard')} code="VN" selected={!design} onSelect={() => choose(null)} />
          {PASSPORT_DESIGNS.filter(item => region === 'all' || item.region === region).map(item =>
            <DesignCard key={item.id} name={item.name} detail={item.landmark} code={item.code} image={item.image} accent={item.accent} selected={item.id === design?.id} onSelect={() => choose(item.id)} />)}
        </div>
      </>}
      {tab === 'style' && onAppearanceChange && (
        <div className="grid gap-4 py-1">
          <div className="grid gap-2">
            <span className="text-ui-label font-semibold text-foreground">{t('profile.passportFoil')}</span>
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">
              {PASSPORT_FOILS.map(foil => (
                <button
                  key={foil}
                  type="button"
                  aria-pressed={activeAppearance.foil === foil}
                  onClick={() => onAppearanceChange({ ...activeAppearance, foil })}
                  className="flex min-h-control-touch cursor-pointer items-center gap-2 rounded-ui-lg border border-border bg-card px-3 py-2 text-ui-label font-medium text-foreground aria-pressed:border-primary aria-pressed:bg-accent aria-pressed:text-primary"
                >
                  <span aria-hidden="true" className={cn('size-5 shrink-0 rounded-full border border-white/60 shadow-xs', FOIL_SWATCH[foil])} />
                  <span className="truncate">{t(FOIL_KEYS[foil])}</span>
                </button>
              ))}
            </div>
          </div>
          <label className="grid gap-1.5 text-ui-label font-semibold text-foreground">
            <span className="flex items-center justify-between gap-2">
              <span>{t('profile.passportTagline')}</span>
              <span className="text-ui-caption font-medium tabular-nums text-muted-foreground">{activeAppearance.tagline.length} / {MAX_PASSPORT_TAGLINE}</span>
            </span>
            <textarea
              rows={3}
              value={activeAppearance.tagline}
              maxLength={MAX_PASSPORT_TAGLINE}
              placeholder={t('profile.passportTaglinePlaceholder')}
              onChange={event => onAppearanceChange({ ...activeAppearance, tagline: event.target.value.replace(/\r?\n/g, ' ').slice(0, MAX_PASSPORT_TAGLINE) })}
              className="w-full resize-none rounded-ui-md border border-border bg-card px-3 py-2 text-ui-body font-normal leading-relaxed text-foreground"
            />
          </label>
        </div>
      )}
      {tab === 'stickers' && onAppearanceChange && (
        <PassportStickerEditor
          appearance={activeAppearance}
          coverImage={design?.image}
          onChange={onAppearanceChange}
        />
      )}
    </DialogContent>
  </Dialog>
}
