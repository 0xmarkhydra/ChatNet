import { useEffect, useRef, useState } from 'react'
import { Heart, X } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'

export type Hearts = { favorites: string[]; toggle: (id: string) => void }

type Props = {
  id: string
  src: string
  label: string
  onSend: () => void
  disabled: boolean
  gif?: boolean
  hearts?: Hearts
}

export default function ChatMediaTile({ id, src, label, onSend, disabled, gif, hearts }: Props) {
  const t = useUiTranslation()
  const [preview, setPreview] = useState(false)
  const press = useRef<{ timer: number; x: number; y: number } | null>(null)
  const suppressClick = useRef(false)
  const dialog = useRef<HTMLDialogElement>(null)
  const saved = hearts?.favorites.includes(id)

  function cancelPress() {
    if (press.current) window.clearTimeout(press.current.timer)
    press.current = null
  }

  function openPreview() {
    cancelPress()
    suppressClick.current = true
    setPreview(true)
  }

  useEffect(() => cancelPress, [])
  useEffect(() => {
    if (preview) dialog.current?.showModal()
  }, [preview])

  const favoriteLabel = t('chat.packFavorite', { name: label })
  return <div className="group relative min-w-0">
    <button type="button" disabled={disabled} aria-label={label} title={label}
      onPointerDown={event => {
        cancelPress()
        suppressClick.current = false
        if (!event.isPrimary || event.button !== 0) return
        press.current = { timer: window.setTimeout(openPreview, 450), x: event.clientX, y: event.clientY }
      }}
      onPointerMove={event => {
        const start = press.current
        if (start && Math.hypot(event.clientX - start.x, event.clientY - start.y) > 8) cancelPress()
      }}
      onPointerLeave={cancelPress} onPointerUp={cancelPress} onPointerCancel={cancelPress}
      onContextMenu={event => { event.preventDefault(); openPreview() }}
      onClick={event => { if (!suppressClick.current || event.detail === 0) onSend() }}
      className={'flex w-full cursor-pointer touch-pan-y select-none items-center justify-center overflow-hidden rounded-ui-md border-0 p-0 hover:bg-accent disabled:opacity-50 ' +
        (gif ? 'aspect-[7/5] bg-muted' : 'h-16 bg-transparent')}>
      <img src={src} alt="" className="pointer-events-none size-full object-contain" draggable={false} loading="lazy" decoding="async" referrerPolicy="no-referrer" />
    </button>
    {hearts && <button type="button" aria-pressed={saved} aria-label={favoriteLabel} title={favoriteLabel}
      onClick={() => hearts.toggle(id)}
      className="absolute right-0 top-0 flex size-6 cursor-pointer items-center justify-center rounded-full border-0 bg-card text-muted-foreground hover:text-primary aria-pressed:text-primary pointer-events-none opacity-0 focus-visible:pointer-events-auto focus-visible:opacity-100 aria-pressed:pointer-events-auto aria-pressed:opacity-100 group-hover:pointer-events-auto group-hover:opacity-100">
      <Heart size={13} fill={saved ? 'currentColor' : 'none'} aria-hidden="true" />
    </button>}
    {preview && <dialog ref={dialog} aria-label={label} onClose={() => setPreview(false)}
      onKeyDown={event => { if (event.key === 'Escape') event.stopPropagation() }}
      className="w-56 max-w-full rounded-ui-lg border border-border bg-card p-ui-3 text-foreground shadow-ui-md backdrop:bg-black/30">
      <div className="flex items-center justify-between gap-ui-1">
        <strong className="line-clamp-2 text-ui-label">{label}</strong>
        <button type="button" aria-label={t('common.close')} onClick={() => dialog.current?.close()}
          className="flex size-9 shrink-0 cursor-pointer items-center justify-center rounded-full border-0 bg-muted text-foreground"><X size={17} /></button>
      </div>
      <img src={src} alt="" className="h-40 w-full object-contain" referrerPolicy="no-referrer" />
      <div className="flex gap-ui-2">
        {hearts && <button type="button" aria-pressed={saved} aria-label={favoriteLabel} onClick={() => hearts.toggle(id)}
          className="flex size-10 cursor-pointer items-center justify-center rounded-full border-0 bg-muted text-muted-foreground aria-pressed:text-primary">
          <Heart size={18} fill={saved ? 'currentColor' : 'none'} />
        </button>}
        <button type="button" disabled={disabled} onClick={() => { dialog.current?.close(); onSend() }}
          className="min-h-10 flex-1 cursor-pointer rounded-full border-0 bg-primary text-ui-label text-primary-foreground">{t('common.send')}</button>
      </div>
    </dialog>}
  </div>
}
