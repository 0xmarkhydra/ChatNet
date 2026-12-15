import { Check, LoaderCircle, Send, AlertCircle } from 'lucide-react'
import { useId, type FormEvent, type RefObject } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'

export const STORY_REPLY_INPUT_LIMIT = 2000
export type StoryReplyState = 'idle' | 'preparing' | 'queued' | 'failed'

export default function StoryReplyComposer({ author, value, state, busy, inputRef, onChange, onFocusChange, onSubmit }: {
  author: string
  value: string
  state: StoryReplyState
  busy: boolean
  inputRef: RefObject<HTMLInputElement | null>
  onChange: (value: string) => void
  onFocusChange: (focused: boolean) => void
  onSubmit: (event: FormEvent<HTMLFormElement>) => void
}) {
  const trUi = useUiTranslation()
  const statusId = useId()
  const canSend = !busy && Boolean(value.trim())
  const nearLimit = value.length >= STORY_REPLY_INPUT_LIMIT - 200
  return (
    <form data-slot="story-reply-composer" className="min-w-0 flex-1" onSubmit={onSubmit}
      onTouchStart={event => event.stopPropagation()} onTouchEnd={event => event.stopPropagation()}
      onTouchCancel={event => event.stopPropagation()}>
      <div className="flex min-w-0 items-center gap-ui-2">
        <input ref={inputRef} value={value} onChange={event => onChange(event.target.value)}
          onFocus={() => onFocusChange(true)} onBlur={() => onFocusChange(false)}
          placeholder={trUi('common.ui.replyToPlaceholder', { name: author })}
          aria-label={trUi('feed.storyReplyInputLabel', { name: author })}
          aria-describedby={statusId} maxLength={STORY_REPLY_INPUT_LIMIT}
          enterKeyHint="send" autoComplete="off"
          className="h-12 min-w-0 flex-1 rounded-full border border-white/60 bg-black/40 px-ui-4 text-[length:var(--soco-type-subtitle)] text-white outline-none placeholder:text-white/75 focus-visible:border-white" />
        <button type="submit" title={trUi('common.ui.sendStoryReply')} aria-label={trUi('common.ui.replyStory')}
          disabled={!canSend} aria-busy={state === 'preparing'}
          className="grid size-12 shrink-0 place-items-center rounded-full border-0 bg-white p-0 text-black transition-colors enabled:cursor-pointer enabled:hover:bg-white/85 disabled:cursor-default disabled:bg-white/15 disabled:text-white/65 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white">
          {state === 'preparing' ? <LoaderCircle size={21} className="motion-safe:animate-spin" aria-hidden="true" /> : <Send size={21} aria-hidden="true" />}
        </button>
      </div>
      <div id={statusId} className="mt-ui-1 flex min-h-5 min-w-0 items-center justify-between gap-ui-2 px-ui-2 text-ui-caption text-white/85">
        <span role="status" aria-live="polite" aria-atomic="true" className="flex min-w-0 items-center gap-1">
          {state === 'preparing' && trUi('feed.storyReplyPreparing')}
          {state === 'queued' && <><Check size={13} className="shrink-0" aria-hidden="true" />{trUi('feed.storyReplyQueued')}</>}
          {state === 'failed' && <><AlertCircle size={13} className="shrink-0" aria-hidden="true" />{trUi('feed.storyReplyRetryDraft')}</>}
        </span>
        {nearLimit && <span className="shrink-0 tabular-nums">{value.length}/{STORY_REPLY_INPUT_LIMIT}</span>}
      </div>
    </form>
  )
}
