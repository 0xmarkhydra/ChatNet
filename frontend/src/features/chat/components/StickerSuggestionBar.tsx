import { useEffect, useMemo, useRef, useState } from 'react'
import { Sparkles, X } from 'lucide-react'
import { useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import type { ApiRequest } from '@/shared/types/api'
import { fetchStickerPacks, fetchStickerSuggestions } from '../api/stickers'
import {
  defaultStickerPacks,
  fetchStickerFile,
  resolveStickerImage,
  resolveStickerLabel,
  suggestCatalogStickers,
  type CatalogSticker,
  type StickerPack,
} from '../utils/soviStickers'

type Props = {
  request?: ApiRequest
  text: string
  disabled: boolean
  onSelect: (file: File) => void
}

export default function StickerSuggestionBar({ request, text, disabled, onSelect }: Props) {
  const trUi = useUiTranslation()
  const locale = useUiLocale()
  const useMemeVi = locale.startsWith('vi')
  const [packs, setPacks] = useState<StickerPack[]>(defaultStickerPacks)
  const [favoriteSlugs, setFavoriteSlugs] = useState<string[]>([])
  const [remoteItems, setRemoteItems] = useState<{ query: string; items: CatalogSticker[] } | null>(null)
  const [dismissedFor, setDismissedFor] = useState<string | null>(null)
  const [busySlug, setBusySlug] = useState<string | null>(null)
  const mountedRef = useRef(true)

  useEffect(() => {
    mountedRef.current = true
    return () => { mountedRef.current = false }
  }, [])

  useEffect(() => {
    if (!request) return
    let active = true
    void fetchStickerPacks(request).then(result => {
      if (!active) return
      if (result.packs.length > 0) setPacks(result.packs)
      setFavoriteSlugs(result.favoriteSlugs)
    }, () => { /* Offline fallback stays active. */ })
    return () => { active = false }
  }, [request])

  const trimmed = text.trim()
  const favSet = useMemo(() => new Set(favoriteSlugs), [favoriteSlugs])
  const localItems = useMemo(
    () => suggestCatalogStickers(packs, trimmed, favSet, 6),
    [packs, trimmed, favSet],
  )

  useEffect(() => {
    if (!request || trimmed.length < 2 || trimmed.startsWith('/')) return
    let active = true
    const timer = window.setTimeout(() => {
      void fetchStickerSuggestions(request, trimmed, 6).then(items => {
        if (active) setRemoteItems({ query: trimmed, items })
      }, () => { /* Keep instant local suggestions on error. */ })
    }, 220)
    return () => { active = false; window.clearTimeout(timer) }
  }, [request, trimmed])

  const suggestions = (remoteItems?.query === trimmed && remoteItems.items.length > 0)
    ? remoteItems.items
    : localItems

  if (disabled || !trimmed || dismissedFor === trimmed || suggestions.length === 0) {
    return null
  }

  async function sendSuggestion(item: CatalogSticker) {
    if (disabled || busySlug) return
    setBusySlug(item.slug)
    try {
      const file = await fetchStickerFile(resolveStickerImage(item, useMemeVi), item.slug)
      if (mountedRef.current) onSelect(file)
    } catch {
      /* Ignore transient sticker fetch errors; user can still send text. */
    } finally {
      if (mountedRef.current) setBusySlug(null)
    }
  }

  return (
    <div
      role="region"
      aria-label={trUi('chat.stickerSuggestTitle')}
      className="col-span-full flex items-center gap-ui-2 rounded-ui-lg border border-border bg-card/95 px-ui-2 py-ui-1 shadow-sm backdrop-blur-md"
    >
      <div className="flex shrink-0 items-center gap-ui-1 pl-ui-1 text-ui-caption font-semibold text-primary">
        <Sparkles size={14} aria-hidden="true" />
        <span className="hidden sm:inline">{trUi('chat.stickerSuggestTitle')}</span>
      </div>
      <div className="flex min-w-0 flex-1 items-center gap-ui-1 overflow-x-auto overscroll-contain py-ui-0.5">
        {suggestions.map(item => {
          const label = resolveStickerLabel(item, locale)
          const src = resolveStickerImage(item, useMemeVi)
          return (
            <button
              key={item.slug}
              type="button"
              disabled={disabled || busySlug === item.slug}
              title={label}
              aria-label={label}
              onClick={() => void sendSuggestion(item)}
              className="group relative flex size-14 shrink-0 cursor-pointer flex-col items-center justify-center rounded-ui-md border border-transparent bg-accent/40 p-ui-1 transition-transform motion-reduce:transition-none hover:scale-105 hover:border-primary/40 hover:bg-accent focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50"
            >
              <img
                src={src}
                alt=""
                draggable={false}
                loading="lazy"
                decoding="async"
                className="size-full object-contain"
              />
            </button>
          )
        })}
      </div>
      <button
        type="button"
        aria-label={trUi('chat.stickerSuggestDismiss')}
        title={trUi('chat.stickerSuggestDismiss')}
        onClick={() => setDismissedFor(trimmed)}
        className="flex min-h-control-touch min-w-control-touch shrink-0 cursor-pointer items-center justify-center rounded-ui-md border-0 bg-transparent text-muted-foreground hover:bg-accent hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring"
      >
        <X size={16} aria-hidden="true" />
      </button>
    </div>
  )
}
