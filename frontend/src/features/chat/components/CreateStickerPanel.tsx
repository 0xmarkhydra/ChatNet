import { useEffect, useRef, useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import {
  composeMemeSticker,
  DEFAULT_MEME_OPTIONS,
  hasMemeEdits,
  MEME_STAMPS,
  type MemeStamp,
} from '../utils/memeStudio'
import { savePersonalSticker } from '../utils/personalStickerStorage'
import type { ApiRequest } from '@/shared/types/api'

type Props = { userId?: number; request: ApiRequest; disabled: boolean; onSelect: (file: File) => void }

export default function CreateStickerPanel({ userId, request, disabled, onSelect }: Props) {
  const trUi = useUiTranslation()
  const [photo, setPhoto] = useState<File>()
  const [baseSticker, setBaseSticker] = useState<File>()
  const [sticker, setSticker] = useState<File>()
  const [preview, setPreview] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [saved, setSaved] = useState(false)
  const [saving, setSaving] = useState(false)
  const [dieCutBorder, setDieCutBorder] = useState(DEFAULT_MEME_OPTIONS.dieCutBorder)
  const [stamp, setStamp] = useState<MemeStamp>(DEFAULT_MEME_OPTIONS.stamp)
  const [caption, setCaption] = useState(DEFAULT_MEME_OPTIONS.caption)
  const previewRef = useRef('')
  const controller = useRef<AbortController | null>(null)
  useEffect(() => () => {
    controller.current?.abort()
    if (previewRef.current) URL.revokeObjectURL(previewRef.current)
  }, [])
  function showImage(image: Blob) {
    if (previewRef.current) URL.revokeObjectURL(previewRef.current)
    const url = URL.createObjectURL(image)
    previewRef.current = url
    setPreview(url)
  }

  useEffect(() => {
    if (!baseSticker) return
    const opts = { dieCutBorder, stamp, caption }
    let active = true
    const timer = window.setTimeout(() => {
      if (!hasMemeEdits(opts)) {
        if (!active) return
        setSticker(baseSticker)
        showImage(baseSticker)
        setSaved(false)
        return
      }
      void composeMemeSticker(baseSticker, opts).then(composed => {
        if (!active) return
        setSticker(composed)
        showImage(composed)
        setSaved(false)
      }, () => { /* Keep prior valid sticker preview on transient canvas error. */ })
    }, hasMemeEdits(opts) ? 120 : 0)
    return () => { active = false; window.clearTimeout(timer) }
  }, [baseSticker, dieCutBorder, stamp, caption])

  async function save() {
    if (userId === undefined || !sticker || saving || saved) return
    setSaving(true)
    setError('')
    try { await savePersonalSticker(userId, sticker); setSaved(true) }
    catch { setError('Không thể lưu. Kiểm tra dung lượng thiết bị hoặc xóa sticker cũ (tối đa 30).') }
    finally { setSaving(false) }
  }

  async function generate() {
    if (!photo || busy || disabled) return
    const pending = new AbortController()
    controller.current = pending
    setBusy(true)
    setError('')
    try {
      const response = await request('/api/chat/stickers/create', { method: 'POST', body: photo, headers: { 'Content-Type': photo.type }, signal: pending.signal })
      if (!response.ok) throw new Error(response.status === 503 ? 'AI tách nền chưa được cấu hình hoặc đang bận.' : response.status === 429 ? 'Đã đạt giới hạn tạo sticker. Vui lòng thử lại sau.' : 'Không thể tách chủ thể trong ảnh. Vui lòng thử ảnh khác.')
      const blob = await response.blob()
      if (blob.type !== 'image/png' || blob.size === 0 || blob.size > 4 * 1024 * 1024) throw new Error('Ảnh sticker không hợp lệ.')
      if (!pending.signal.aborted) {
        const file = new File([blob], 'sticker.png', { type: 'image/png' })
        setBaseSticker(file)
        setSticker(file)
        showImage(file)
        setSaved(false)
      }
    } catch (cause) {
      if (!pending.signal.aborted) setError(cause instanceof Error ? cause.message : 'Không thể tạo sticker.')
    } finally {
      if (!pending.signal.aborted) setBusy(false)
    }
  }

  const chipClass = 'min-h-control-touch shrink-0 rounded-ui-md border border-border bg-card px-ui-2 text-ui-caption font-medium text-foreground aria-pressed:border-primary aria-pressed:bg-accent aria-pressed:text-primary'

  return <div className="flex min-h-0 flex-col gap-ui-2 overflow-y-auto">
    <label className="text-ui-label font-medium">{trUi('chat.stickerChoosePhoto')}
      <input type="file" accept="image/jpeg,image/png" disabled={busy || saving || disabled} className="mt-ui-1 block w-full text-ui-caption"
        onChange={event => {
          const selected = event.currentTarget.files?.[0]
          event.currentTarget.value = ''
          setError('')
          if (!selected) return
          if (!['image/jpeg', 'image/png'].includes(selected.type) || selected.size > 8 * 1024 * 1024) { setError('Chỉ hỗ trợ JPG/PNG tối đa 8 MB.'); return }
          setPhoto(selected); setBaseSticker(undefined); setSticker(undefined); setSaved(false); showImage(selected)
        }} />
    </label>
    {photo && preview && <div className="flex shrink-0 items-center justify-center rounded-ui-md border border-border bg-accent p-ui-2">
      <img src={preview} alt={sticker ? trUi('chat.stickerProcessedAlt') : trUi('chat.stickerSelectedAlt')} className="max-h-40 max-w-full object-contain" />
    </div>}
    {baseSticker && <div className="flex flex-col gap-ui-2 rounded-ui-md border border-border bg-card p-ui-2">
      <div className="flex items-center justify-between gap-ui-2">
        <span className="text-ui-caption font-medium text-muted-foreground">{trUi('chat.memeStampLabel')}</span>
        <button type="button" aria-pressed={dieCutBorder} onClick={() => setDieCutBorder(v => !v)} className={chipClass}>
          {trUi('chat.memeBorder')}
        </button>
      </div>
      <div className="flex gap-ui-1 overflow-x-auto overscroll-contain">
        <button type="button" aria-pressed={stamp === 'none'} onClick={() => setStamp('none')} className={chipClass}>
          {trUi('chat.memeStampNone')}
        </button>
        {MEME_STAMPS.map(item => (
          <button key={item.id} type="button" aria-pressed={stamp === item.id} onClick={() => setStamp(item.id)} className={chipClass}>
            {item.label}
          </button>
        ))}
      </div>
      <input
        type="text"
        value={caption}
        maxLength={28}
        aria-label={trUi('chat.memeCaptionPlaceholder')}
        placeholder={trUi('chat.memeCaptionPlaceholder')}
        onChange={event => setCaption(event.target.value)}
        className="min-h-control-touch w-full rounded-ui-md border border-border bg-card px-ui-3 text-ui-label text-foreground"
      />
    </div>}
    <p className="text-ui-caption text-muted-foreground">{trUi('chat.stickerPrivacy')}</p>
    {!sticker ? <button type="button" disabled={!photo || busy || disabled} onClick={() => void generate()} className="min-h-control-touch rounded-ui-md bg-primary px-ui-3 text-primary-foreground disabled:opacity-50">{busy ? trUi('chat.stickerAiProcessing') : trUi('chat.stickerRemoveBackground')}</button>
      : <div className="flex gap-ui-2">
        <button type="button" disabled={disabled || saving} onClick={() => onSelect(sticker)} className="min-h-control-touch flex-1 rounded-ui-md bg-primary px-ui-3 text-primary-foreground">{trUi('chat.stickerSend')}</button>
        <button type="button" disabled={disabled || saving || saved || userId === undefined} onClick={() => void save()} className="min-h-control-touch flex-1 rounded-ui-md border border-border px-ui-2 disabled:opacity-50">{saved ? trUi('chat.stickerSaved') : saving ? trUi('chat.stickerSaving') : trUi('chat.stickerSave')}</button>
      </div>}
    {error && <p role="alert" className="text-ui-label text-danger">{error}</p>}
  </div>
}