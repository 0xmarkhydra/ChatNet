import { useMemo, useState } from 'react'
import { Plus, X } from 'lucide-react'
import {
  defaultStickerPacks,
  resolvePackName,
  resolveStickerImage,
  resolveStickerLabel,
} from '../../chat'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import {
  PASSPORT_SLOTS,
  placeStickerInSlot,
  type PassportAppearance,
  type PassportSlotId,
} from '../utils/passportAppearance'

type Props = {
  appearance: PassportAppearance
  coverImage?: string
  onChange: (next: PassportAppearance) => void
}

/** Simple fixed-slot sticker board: pick a slot, tap a sticker, done. */
export default function PassportStickerEditor({ appearance, onChange }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const useMemeVi = locale.startsWith('vi')
  const [activeSlot, setActiveSlot] = useState<PassportSlotId>('cover-tl')
  const [packSlug, setPackSlug] = useState<string>('real-cats')

  const activePack = useMemo(
    () => defaultStickerPacks.find(pack => pack.slug === packSlug) ?? defaultStickerPacks[0],
    [packSlug],
  )
  const stickerBySlot = useMemo(
    () => new Map(appearance.stickers.map(st => [st.id, st])),
    [appearance.stickers],
  )

  const coverSlots = PASSPORT_SLOTS.filter(slot => slot.target === 'cover')
  const identitySlots = PASSPORT_SLOTS.filter(slot => slot.target === 'identity')

  const stick = (url: string) => {
    onChange({
      ...appearance,
      stickers: placeStickerInSlot(appearance.stickers, activeSlot, url),
    })
  }

  const clearSlot = (slotId: PassportSlotId) => {
    onChange({
      ...appearance,
      stickers: appearance.stickers.filter(st => st.id !== slotId),
    })
  }

  const renderSlot = (slotId: PassportSlotId) => {
    const placed = stickerBySlot.get(slotId)
    const selected = activeSlot === slotId
    return (
      <div
        key={slotId}
        className={cn(
          'relative flex aspect-square items-center justify-center rounded-ui-lg border-2 bg-card p-1.5',
          selected ? 'border-primary bg-accent/40' : placed ? 'border-border' : 'border-dashed border-border',
        )}
      >
        <button
          type="button"
          aria-pressed={selected}
          aria-label={t('profile.passportStickers')}
          onClick={() => setActiveSlot(slotId)}
          className="flex size-full cursor-pointer items-center justify-center border-0 bg-transparent p-0 focus-visible:outline-2 focus-visible:outline-primary"
        >
          {placed ? (
            <img src={placed.url} alt="" draggable={false} className="size-full select-none object-contain" />
          ) : (
            <Plus size={18} className="text-muted-foreground" aria-hidden="true" />
          )}
        </button>
        {placed && (
          <button
            type="button"
            aria-label={t('profile.passportStickerRemove')}
            onClick={() => clearSlot(slotId)}
            className="absolute -right-1.5 -top-1.5 flex size-6 cursor-pointer items-center justify-center rounded-full border border-border bg-card text-foreground shadow-xs hover:text-danger focus-visible:outline-2 focus-visible:outline-primary"
          >
            <X size={12} aria-hidden="true" />
          </button>
        )}
      </div>
    )
  }

  return (
    <div className="flex min-h-0 flex-col gap-3 overflow-y-auto overscroll-contain p-1">
      <div className="grid gap-3 sm:grid-cols-[2fr_1fr]">
        <div className="grid gap-1.5 rounded-ui-lg border border-border bg-accent/20 p-2.5">
          <span className="text-ui-caption font-semibold text-foreground">{t('profile.passportTargetCover')}</span>
          <div className="grid grid-cols-4 gap-2">
            {coverSlots.map(slot => renderSlot(slot.id))}
          </div>
        </div>
        <div className="grid gap-1.5 rounded-ui-lg border border-border bg-accent/20 p-2.5">
          <span className="text-ui-caption font-semibold text-foreground">{t('profile.passportTargetIdentity')}</span>
          <div className="grid grid-cols-4 gap-2 sm:grid-cols-2">
            {identitySlots.map(slot => renderSlot(slot.id))}
          </div>
        </div>
      </div>

      <div className="flex flex-col gap-2">
        <div className="flex items-center justify-between gap-2">
          <span className="text-ui-label font-semibold text-foreground">{t('profile.passportStickerAdd')}</span>
          <span className="text-ui-caption tabular-nums text-muted-foreground">
            {appearance.stickers.length} / {PASSPORT_SLOTS.length}
          </span>
        </div>
        <div className="flex gap-1 overflow-x-auto overscroll-contain pb-1">
          {defaultStickerPacks.map(pack => (
            <button
              key={pack.slug}
              type="button"
              aria-pressed={packSlug === pack.slug}
              onClick={() => setPackSlug(pack.slug)}
              className="min-h-control-touch shrink-0 rounded-ui-md border border-border bg-card px-2.5 text-ui-caption font-medium text-foreground aria-pressed:border-primary aria-pressed:bg-accent aria-pressed:text-primary"
            >
              {resolvePackName(pack, locale).split('—')[0]?.trim()}
            </button>
          ))}
        </div>
        <div className="grid max-h-48 grid-cols-5 gap-1.5 overflow-y-auto overscroll-contain rounded-ui-md border border-border bg-accent/25 p-1.5 sm:grid-cols-6">
          {activePack.stickers.map(item => {
            const url = resolveStickerImage(item, useMemeVi)
            const label = resolveStickerLabel(item, locale)
            return (
              <button
                key={item.slug}
                type="button"
                title={label}
                aria-label={label}
                onClick={() => stick(url)}
                className="flex aspect-square cursor-pointer items-center justify-center rounded-ui-md border-0 bg-card p-1 hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring"
              >
                <img src={url} alt="" draggable={false} loading="lazy" decoding="async" className="size-full object-contain" />
              </button>
            )
          })}
        </div>
      </div>
    </div>
  )
}
