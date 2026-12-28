import { useEffect, useRef, useState } from 'react'
import ChatMediaTile, { type Hearts } from './ChatMediaTile'
import { useUiTranslation } from '@/shared/i18n/locale'
import { loadStickerFile } from '../api/loadStickerFile'
import { matchesSearch, type PackItem, type StickerPack } from '../utils/stickerPacks'

type Props = {
  packs: StickerPack[]
  query: string
  disabled: boolean
  onSelect: (file: File, id: string) => void
  hearts?: Hearts
  saved?: string[]
  gif?: boolean
  hideEmpty?: boolean
}

export default function PackGrid({ packs, query, disabled, onSelect, hearts, saved, gif, hideEmpty }: Props) {
  const t = useUiTranslation()
  const pending = useRef<AbortController | null>(null)
  const [busy, setBusy] = useState(false)
  const [failed, setFailed] = useState(false)
  useEffect(() => () => pending.current?.abort(), [])

  async function choose(item: PackItem) {
    if (pending.current || disabled) return
    const controller = new AbortController()
    pending.current = controller
    setBusy(true)
    setFailed(false)
    try {
      const file = await loadStickerFile(item, controller.signal)
      if (!controller.signal.aborted) onSelect(file, item.id)
    } catch {
      if (!controller.signal.aborted) setFailed(true)
    } finally {
      pending.current = null
      if (!controller.signal.aborted) setBusy(false)
    }
  }

  const groups = packs.flatMap(pack => {
    const items = pack.items.filter(item => (!saved || saved.includes(item.id)) &&
      matchesSearch([t(pack.label), t(item.mood), item.keywords].join(' '), query))
    if (saved) items.sort((a, b) => saved.indexOf(a.id) - saved.indexOf(b.id))
    return items.length ? [{ ...pack, items }] : []
  })
  if (saved) groups.sort((a, b) => saved.indexOf(a.items[0].id) - saved.indexOf(b.items[0].id))

  return <>
    {failed && <p role="alert" className="text-ui-caption text-destructive">{t('chat.packLoadFailed')}</p>}
    {!groups.length && !hideEmpty && <p role="status" className="text-center text-ui-label text-muted-foreground">{t(gif ? 'chat.packNoGif' : 'chat.noSticker')}</p>}
    {groups.map(pack => <section key={pack.id} aria-label={t(pack.label)} aria-busy={busy}>
      {!gif && <div className="mb-ui-2 flex items-center justify-between gap-ui-1 text-ui-label">
        <strong>{t(pack.label)}</strong>
        <span className="rounded-full bg-accent px-ui-2 text-ui-caption text-primary">{t('chat.packStill')}</span>
      </div>}
      <div className={gif ? 'grid grid-cols-2 gap-ui-2' : 'grid grid-cols-4 gap-x-ui-2 gap-y-ui-1 pb-ui-1'}>
        {pack.items.map(item => <ChatMediaTile key={item.id} id={item.id} src={item.src}
          label={t(pack.label) + ' · ' + t(item.mood)} gif={gif} hearts={hearts}
          disabled={disabled || busy} onSend={() => void choose(item)} />)}
      </div>
    </section>)}
  </>
}
