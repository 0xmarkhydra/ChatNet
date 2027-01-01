import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { ArrowLeft, CalendarClock, ClipboardList, Clock3, FileText, Film, Images, Plus, Smile, Sticker } from 'lucide-react'
import ChatEmojiPicker from './ChatEmojiPicker'
import type { ApiRequest } from '@/shared/types/api'
import ChatStickerPicker from './ChatStickerPicker'
import GiphyPicker from './GiphyPicker'
import { positionChatComposerMenu, type ChatComposerMenuPosition } from '../utils/positionChatComposerMenu'
import type { GroupActivityKind } from './GroupActivities'
import './ChatEmojiPicker.css'

type MenuMode = 'closed' | 'actions' | 'emoji' | 'sticker' | 'giphy'

type Props = {
  disabled: boolean
  onAttachFile: () => void
  onAttachMedia: () => void
  onInsertEmoji: (emoji: string) => void
  request?: ApiRequest
  userId?: number
  onSelectGiphy?: (url: string) => void
  onSelectSticker?: (file: File) => void
  onSelectCatalogSticker?: (slug: string, captionVi: boolean) => void
  onSchedule?: () => void
  onQuickReplies?: () => void
  onGroupActivity?: (kind: GroupActivityKind) => void
}

export default function ChatComposerPlusMenu({ disabled, onAttachFile, onAttachMedia, onInsertEmoji, request, userId, onSelectSticker, onSelectCatalogSticker, onSelectGiphy, onSchedule, onQuickReplies, onGroupActivity }: Props) {
  const trUi = useUiTranslation()

  const [mode, setMode] = useState<MenuMode>('closed')
  const [position, setPosition] = useState<ChatComposerMenuPosition | null>(null)
  const triggerRef = useRef<HTMLButtonElement>(null)
  const actionHeight = 198 + (onSelectGiphy ? 44 : 0) + (onSelectSticker ? 44 : 0) + (onSchedule ? 44 : 0) + (onQuickReplies ? 44 : 0)
  const groupHeight = onGroupActivity ? 132 : 0
  const panelRef = useRef<HTMLDivElement>(null)

  function locate(nextMode: Exclude<MenuMode, 'closed'>) {
    const trigger = triggerRef.current
    if (!trigger) return
    const visual = window.visualViewport
    setPosition(positionChatComposerMenu(trigger.getBoundingClientRect(), {
      left: visual?.offsetLeft ?? 0,
      top: visual?.offsetTop ?? 0,
      width: visual?.width ?? window.innerWidth,
      height: visual?.height ?? window.innerHeight,
    }, nextMode !== 'actions' ? 430 : actionHeight + groupHeight))
  }

  function show(nextMode: Exclude<MenuMode, 'closed'>) {
    locate(nextMode)
    setMode(nextMode)
  }

  useEffect(() => {
    if (mode === 'closed') return
    function onPointerDown(event: PointerEvent) {
      if (!(event.target instanceof Node)) return
      if (!triggerRef.current?.contains(event.target) && !panelRef.current?.contains(event.target)) {
        setMode('closed')
      }
    }
    function onKeyDown(event: KeyboardEvent) {
      if (event.key === 'Escape') {
        event.stopPropagation()
        setMode('closed')
        triggerRef.current?.focus()
      }
    }
    function onViewportChange() {
      const trigger = triggerRef.current
      if (!trigger) return
      const visual = window.visualViewport
      setPosition(positionChatComposerMenu(trigger.getBoundingClientRect(), {
        left: visual?.offsetLeft ?? 0,
        top: visual?.offsetTop ?? 0,
        width: visual?.width ?? window.innerWidth,
        height: visual?.height ?? window.innerHeight,
      }, mode !== 'actions' ? 430 : actionHeight + groupHeight))
    }
    document.addEventListener('pointerdown', onPointerDown)
    document.addEventListener('keydown', onKeyDown)
    window.addEventListener('resize', onViewportChange)
    window.addEventListener('scroll', onViewportChange, true)
    window.visualViewport?.addEventListener('resize', onViewportChange)
    window.visualViewport?.addEventListener('scroll', onViewportChange)
    return () => {
      document.removeEventListener('pointerdown', onPointerDown)
      document.removeEventListener('keydown', onKeyDown)
      window.removeEventListener('resize', onViewportChange)
      window.removeEventListener('scroll', onViewportChange, true)
      window.visualViewport?.removeEventListener('resize', onViewportChange)
      window.visualViewport?.removeEventListener('scroll', onViewportChange)
    }
  }, [mode, triggerRef, actionHeight, groupHeight])

  useEffect(() => {
    if (mode !== 'closed') {
      const panel = panelRef.current
      const active = panel?.querySelector<HTMLButtonElement>('button[aria-pressed="true"]') ?? panel?.querySelector('button')
      active?.focus({ preventScroll: true })
    }
  }, [mode])

  const choose = (action: () => void) => {
    setMode('closed')
    triggerRef.current?.focus({ preventScroll: true })
    action()
  }

  return (
    <>
      <button
        ref={triggerRef}
        className="ghost-action attach-button chat-plus-trigger"
        type="button"
        disabled={disabled}
        aria-label={trUi("chat.openComposerMenu")}
        aria-haspopup="dialog"
        aria-expanded={mode !== 'closed'}
        title={trUi("chat.composeOptions")}
        onClick={() => mode === 'closed' ? show('actions') : setMode('closed')}
      >
        <Plus className="chat-composer-plus" size={22} aria-hidden="true" />
      </button>
      {mode !== 'closed' && position && createPortal(
        <div
          ref={panelRef}
          className={mode === 'actions' ? 'chat-composer-plus-popover' :
            'chat-composer-plus-popover [scrollbar-width:none] [&::-webkit-scrollbar]:hidden [&_*]:[scrollbar-width:none] [&_*::-webkit-scrollbar]:hidden [&_.chat-emoji-picker-grid]:grid-cols-[repeat(auto-fill,minmax(36px,1fr))]! [&_.chat-emoji-picker-grid>button]:aspect-auto'}
          role="dialog"
          aria-label={mode === 'emoji' ? trUi("chat.selectEmoji") : mode === 'sticker' ? trUi("chat.selectSticker") : mode === 'giphy' ? trUi("chat.giphy") : trUi("chat.addMessageContent")}
          style={{ left: position.left, top: position.top, width: position.width, maxHeight: position.maxHeight }}
        >
          {mode === 'actions' ? (
            <>
              <p className="chat-composer-plus-title">{trUi("chat.composeOptions")}</p>
              <button type="button" className="chat-composer-plus-option" onClick={() => choose(onAttachFile)}>
                <FileText size={19} aria-hidden="true" /><span>{trUi("chat.file")}</span>
              </button>
              <button type="button" className="chat-composer-plus-option" onClick={() => choose(onAttachMedia)}>
                <Images size={19} aria-hidden="true" /><span>{trUi("common.photoSlashVideo")}</span>
              </button>
              <button type="button" className="chat-composer-plus-option" onClick={() => show('emoji')}>
                <Smile size={19} aria-hidden="true" /><span>Emoji</span>
              </button>
              {onSelectSticker && <button type="button" className="chat-composer-plus-option" onClick={() => show('sticker')}>
                <Sticker size={19} aria-hidden="true" /><span>{trUi("chat.stickerLabel")}</span>
              </button>}
              {onSelectGiphy && <button type="button" className="chat-composer-plus-option" onClick={() => show('giphy')}><Film size={19} aria-hidden="true" /><span>{trUi("chat.gif")}</span></button>}
              {onQuickReplies && <button type="button" className="chat-composer-plus-option" onClick={() => choose(onQuickReplies)}><ClipboardList size={19}/><span>{trUi("chat.quickMessage")}</span></button>}
              {onSchedule && (
                <button type="button" className="chat-composer-plus-option" onClick={() => choose(onSchedule)}>
                  <Clock3 size={19} aria-hidden="true" /><span>{trUi("chat.scheduleSend")}</span>
                </button>
              )}
              {onGroupActivity && <>
                <button type="button" className="chat-composer-plus-option" onClick={() => choose(() => onGroupActivity('poll'))}>
                  <ClipboardList size={19} aria-hidden="true" /><span>{trUi("chat.poll")}</span>
                </button>
                <button type="button" className="chat-composer-plus-option" onClick={() => choose(() => onGroupActivity('note'))}>
                  <FileText size={19} aria-hidden="true" /><span>{trUi("chat.groupNote")}</span>
                </button>
                <button type="button" className="chat-composer-plus-option" onClick={() => choose(() => onGroupActivity('reminder'))}>
                  <CalendarClock size={19} aria-hidden="true" /><span>{trUi("chat.groupReminder")}</span>
                </button>
              </>}
            </>
          ) : (
            <>
              <div className="mb-ui-1 flex items-center gap-ui-1">
                <button type="button" aria-label={trUi("chat.backMoreMenu")} onClick={() => show('actions')}
                  className="flex size-9 cursor-pointer items-center justify-center rounded-full border-0 bg-transparent text-muted-foreground hover:bg-muted">
                  <ArrowLeft size={19} aria-hidden="true" />
                </button>
                <div role="group" aria-label={trUi('chat.addMessageContent')} className="flex min-w-0 flex-1 rounded-full bg-muted p-ui-1">
                  {([['emoji', 'Emoji', true], ['sticker', trUi('chat.stickerLabel'), onSelectSticker], ['giphy', trUi('chat.gif'), onSelectGiphy]] as const)
                    .map(([id, label, enabled]) => enabled && <button key={id} type="button" aria-pressed={mode === id}
                      onClick={() => show(id)}
                      className="min-h-9 min-w-0 flex-auto cursor-pointer whitespace-nowrap rounded-full border-0 bg-transparent px-ui-1 text-ui-label font-semibold text-muted-foreground aria-pressed:bg-card aria-pressed:text-primary aria-pressed:shadow-ui-sm">
                      {label}
                    </button>)}
                </div>
              </div>
              {mode === 'giphy' && onSelectGiphy ? <GiphyPicker key={userId} userId={userId} disabled={disabled}
                onFile={onSelectSticker ? file => choose(() => onSelectSticker(file)) : undefined}
                onSelect={url => choose(() => onSelectGiphy(url))} />
                : mode === 'sticker' && onSelectSticker ? <ChatStickerPicker request={request} userId={userId} disabled={disabled}
                  onSelect={file => choose(() => onSelectSticker(file))} onSelectCatalog={onSelectCatalogSticker ? (slug, captionVi) => choose(() => onSelectCatalogSticker(slug, captionVi)) : undefined} onSelectOnline={onSelectGiphy ? url => choose(() => onSelectGiphy(url)) : undefined} />
                : <ChatEmojiPicker onSelect={emoji => choose(() => onInsertEmoji(emoji))} />}
            </>
          )}
        </div>,
        document.body,
      )}
    </>
  )
}
