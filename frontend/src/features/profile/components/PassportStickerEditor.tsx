import { useMemo, useState } from 'react'
import { RotateCcw, Trash2 } from 'lucide-react'
import {
  defaultStickerPacks,
  resolvePackName,
  resolveStickerImage,
  resolveStickerLabel,
} from '../../chat'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'
import {
  createPassportStickerId,
  MAX_PASSPORT_STICKERS,
  type PassportAppearance,
  type PassportStickerPlacement,
  type PassportStickerTarget,
} from '../utils/passportAppearance'

type Props = {
  appearance: PassportAppearance
  coverImage?: string
  onChange: (next: PassportAppearance) => void
}

export default function PassportStickerEditor({ appearance, coverImage, onChange }: Props) {
  const t = useUiTranslation()
  const locale = useUiLocale()
  const useMemeVi = locale.startsWith('vi')
  const [target, setTarget] = useState<PassportStickerTarget>('cover')
  const [packSlug, setPackSlug] = useState<string>('real-cats')
  const [selectedId, setSelectedId] = useState<string | null>(() => appearance.stickers[0]?.id ?? null)

  const activePack = useMemo(
    () => defaultStickerPacks.find(pack => pack.slug === packSlug) ?? defaultStickerPacks[0],
    [packSlug],
  )
  const targetStickers = appearance.stickers.filter(st => st.target === target)
  const selected = appearance.stickers.find(st => st.id === selectedId && st.target === target) ?? targetStickers[0] ?? null
  const remaining = MAX_PASSPORT_STICKERS - appearance.stickers.length

  const updateSticker = (id: string, patch: Partial<PassportStickerPlacement>) => {
    onChange({
      ...appearance,
      stickers: appearance.stickers.map(st => (st.id === id ? { ...st, ...patch } : st)),
    })
  }

  const addSticker = (url: string) => {
    if (remaining <= 0) return
    const next: PassportStickerPlacement = {
      id: createPassportStickerId(),
      url,
      target,
      x: 72,
      y: 74,
      scale: 1,
      rotate: target === 'cover' ? -6 : 6,
    }
    onChange({ ...appearance, stickers: [...appearance.stickers, next] })
    setSelectedId(next.id)
  }

  const removeSticker = (id: string) => {
    const stickers = appearance.stickers.filter(st => st.id !== id)
    onChange({ ...appearance, stickers })
    if (selectedId === id) setSelectedId(stickers[0]?.id ?? null)
  }

  const moveOnPreview = (event: React.MouseEvent<HTMLDivElement>) => {
    if (!selected) return
    const rect = event.currentTarget.getBoundingClientRect()
    const x = Math.round(Math.max(8, Math.min(92, ((event.clientX - rect.left) / rect.width) * 100)))
    const y = Math.round(Math.max(8, Math.min(92, ((event.clientY - rect.top) / rect.height) * 100)))
    updateSticker(selected.id, { x, y })
  }

  return (
    <div className="grid min-h-0 gap-3 overflow-y-auto overscroll-contain p-1 sm:grid-cols-[176px_minmax(0,1fr)]">
      <div className="flex flex-col items-center gap-2">
        <div role="group" aria-label={t('profile.passportStickerTarget')} className="flex w-full gap-1">
          {([
            ['cover', 'profile.passportTargetCover'],
            ['identity', 'profile.passportTargetIdentity'],
          ] as const).map(([id, key]) => (
            <button
              key={id}
              type="button"
              aria-pressed={target === id}
              onClick={() => setTarget(id)}
              className="min-h-control-touch flex-1 rounded-ui-md border border-border bg-card px-2 text-ui-caption font-medium text-foreground aria-pressed:border-primary aria-pressed:bg-accent aria-pressed:text-primary"
            >
              {t(key)}
            </button>
          ))}
        </div>

        <div
          role="application"
          aria-label={t('profile.passportStickerTapHint')}
          onClick={moveOnPreview}
          className={cn(
            'relative aspect-[3/4.2] w-full max-w-44 cursor-crosshair overflow-hidden rounded-ui-lg border border-border shadow-ui-sm',
            target === 'cover' ? 'bg-(--cover)' : 'bg-indigo-50',
          )}
        >
          {target === 'cover' && coverImage && (
            <img src={coverImage} alt="" draggable={false} className="pointer-events-none absolute inset-0 size-full object-cover opacity-55" />
          )}
          <div aria-hidden="true" className={cn('pointer-events-none absolute inset-3 rounded-ui-md border border-dashed', target === 'cover' ? 'border-white/30' : 'border-indigo-300/70')} />
          {targetStickers.map(st => {
            const active = selected?.id === st.id
            return (
              <button
                key={st.id}
                type="button"
                aria-label={t('profile.passportStickers')}
                onClick={event => { event.stopPropagation(); setSelectedId(st.id) }}
                style={{
                  left: `${st.x}%`,
                  top: `${st.y}%`,
                  transform: `translate(-50%, -50%) scale(${st.scale}) rotate(${st.rotate}deg)`,
                }}
                className={cn(
                  'absolute size-[28%] cursor-pointer border-0 bg-transparent p-0 focus-visible:outline-2 focus-visible:outline-primary',
                  active && 'ring-2 ring-primary ring-offset-1 rounded-ui-sm',
                )}
              >
                <img src={st.url} alt="" draggable={false} className="size-full select-none object-contain drop-shadow-sm" />
              </button>
            )
          })}
        </div>
        <span className="text-center text-ui-caption text-muted-foreground">{t('profile.passportStickerTapHint')}</span>
      </div>

      <div className="flex min-w-0 flex-col gap-3">
        {selected ? (
          <div className="grid gap-2 rounded-ui-lg border border-border bg-card p-3">
            <div className="flex items-center justify-between gap-2">
              <strong className="text-ui-label font-semibold text-foreground">{t('profile.passportStickerAdjust')}</strong>
              <div className="flex gap-1">
                <Button
                  type="button"
                  size="sm"
                  variant="ghost"
                  aria-label={t('profile.passportStickerReset')}
                  onClick={() => updateSticker(selected.id, { x: 72, y: 74, scale: 1, rotate: 0 })}
                >
                  <RotateCcw size={14} aria-hidden="true" />
                </Button>
                <Button
                  type="button"
                  size="sm"
                  variant="ghost"
                  className="text-danger"
                  aria-label={t('profile.passportStickerRemove')}
                  onClick={() => removeSticker(selected.id)}
                >
                  <Trash2 size={14} aria-hidden="true" />
                </Button>
              </div>
            </div>
            <label className="grid gap-1 text-ui-caption text-muted-foreground">
              <span>{t('profile.passportStickerScale')} ({Math.round(selected.scale * 100)}%)</span>
              <input
                type="range"
                min={0.6}
                max={1.6}
                step={0.05}
                value={selected.scale}
                onChange={e => updateSticker(selected.id, { scale: Number(e.target.value) })}
                className="w-full accent-primary"
              />
            </label>
            <label className="grid gap-1 text-ui-caption text-muted-foreground">
              <span>{t('profile.passportStickerRotate')} ({Math.round(selected.rotate)}°)</span>
              <input
                type="range"
                min={-45}
                max={45}
                step={1}
                value={selected.rotate}
                onChange={e => updateSticker(selected.id, { rotate: Number(e.target.value) })}
                className="w-full accent-primary"
              />
            </label>
          </div>
        ) : (
          <p className="m-0 rounded-ui-lg border border-dashed border-border p-3 text-ui-caption text-muted-foreground">
            {t('profile.passportStickerEmpty')}
          </p>
        )}

        <div className="flex flex-col gap-2">
          <div className="flex items-center justify-between gap-2">
            <span className="text-ui-label font-semibold text-foreground">{t('profile.passportStickerAdd')}</span>
            <span className="text-ui-caption tabular-nums text-muted-foreground">
              {appearance.stickers.length} / {MAX_PASSPORT_STICKERS}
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
          <div className="grid max-h-44 grid-cols-5 gap-1.5 overflow-y-auto overscroll-contain rounded-ui-md border border-border bg-accent/25 p-1.5 sm:grid-cols-6">
            {activePack.stickers.map(item => {
              const url = resolveStickerImage(item, useMemeVi)
              const label = resolveStickerLabel(item, locale)
              return (
                <button
                  key={item.slug}
                  type="button"
                  disabled={remaining <= 0}
                  title={label}
                  aria-label={label}
                  onClick={() => addSticker(url)}
                  className="flex aspect-square cursor-pointer items-center justify-center rounded-ui-md border-0 bg-card p-1 hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-40"
                >
                  <img src={url} alt="" draggable={false} loading="lazy" decoding="async" className="size-full object-contain" />
                </button>
              )
            })}
          </div>
        </div>
      </div>
    </div>
  )
}
