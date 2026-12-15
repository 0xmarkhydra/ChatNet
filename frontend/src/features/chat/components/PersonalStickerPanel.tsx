import { useEffect, useRef, useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Trash2 } from 'lucide-react'
import { listPersonalStickers, removePersonalSticker, type PersonalSticker } from '../utils/personalStickerStorage'

function PersonalImage({ image }: { image: Blob }) {
  const ref = useRef<HTMLImageElement>(null)
  useEffect(() => {
    const url = URL.createObjectURL(image)
    if (ref.current) ref.current.src = url
    return () => URL.revokeObjectURL(url)
  }, [image])
  return <img ref={ref} alt="" className="size-full object-contain" draggable={false} />
}

export default function PersonalStickerPanel({ userId, disabled, onSelect }: { userId?: number; disabled: boolean; onSelect: (file: File) => void }) {
  const trUi = useUiTranslation()
  const [items, setItems] = useState<PersonalSticker[]>()
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    if (userId === undefined) return
    let active = true
    void listPersonalStickers(userId).then(value => { if (active) setItems(value) }, () => { if (active) setError('Không thể tải sticker cá nhân.') })
    return () => { active = false }
  }, [userId])
  async function remove(id: string) {
    if (userId === undefined || busy) return
    setBusy(true)
    setError('')
    try {
      await removePersonalSticker(userId, id)
      setItems(previous => previous?.filter(item => item.id !== id))
    } catch { setError('Không thể xóa sticker.') }
    finally { setBusy(false) }
  }
  return <div className="min-h-0 max-h-64 overflow-y-auto overscroll-contain">
    <p className="text-ui-caption text-muted-foreground">{trUi('chat.stickerPersonalNote')}</p>
    {error && <p role="alert">{error}</p>}
    {userId === undefined ? <p role="status">{trUi('chat.stickerSignIn')}</p> : !items && !error ? <p role="status">{trUi('chat.stickerLoading')}</p> : items?.length === 0 ? <p role="status">{trUi('chat.stickerEmpty')}</p> : null}
    <div className="grid grid-cols-4 gap-ui-2">
      {items?.map(item => <div key={item.id} className="relative">
        <button type="button" disabled={disabled || busy} aria-label={trUi('chat.stickerSendPersonal')} className="flex aspect-square w-full items-center justify-center rounded-ui-md bg-transparent p-ui-1 hover:bg-accent" onClick={() => onSelect(new File([item.image], 'sticker.png', { type: 'image/png' }))}>
          <PersonalImage image={item.image} />
        </button>
        <button type="button" disabled={busy} aria-label={trUi('chat.stickerDeletePersonal')} className="absolute right-0 top-0 flex size-7 items-center justify-center rounded-ui-sm border-0 bg-card" onClick={() => void remove(item.id)}><Trash2 size={14} /></button>
      </div>)}
    </div>
  </div>
}