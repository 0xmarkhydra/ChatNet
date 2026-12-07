import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, useState } from 'react'
import { ImagePlus } from 'lucide-react'
import { ProfileOverlay } from '../../profile'
import type { StoryDraft, TextStoryInput, MediaStoryInput } from '../types'
import StoryComposer from './StoryComposer'
import { saveStoryDraft, loadStoryDraft, listStoryDraftKeys, deleteStoryDraft } from '../lib/storyDraftStorage'
import StoryTextComposer from './StoryTextComposer'
import { STORY_MEDIA_ACCEPT, storyMediaError } from '../utils/storyMedia'

export type StoryDraftOverlayProps = {
  createStory: (input: MediaStoryInput | TextStoryInput, draft: StoryDraft) => Promise<boolean>
  mediaUploading: 'chat' | 'feed' | 'story' | 'profile' | null
  setStoryDraft: (draft: StoryDraft | null) => void
  storyBusy: boolean
  storyDraft: StoryDraft
  draftKey?: string
}

const choiceCard = 'flex h-[clamp(9.5rem,34vw,16.5rem)] min-w-0 cursor-pointer flex-col items-center justify-center gap-2 rounded-xl border-0 px-2 py-4 text-center text-sm font-semibold leading-snug text-white shadow-sm ring-1 ring-white/15 ring-inset hover:brightness-110 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring sm:gap-3 sm:px-4 sm:text-base'
const choiceIcon = 'grid size-10 shrink-0 place-items-center rounded-full bg-white font-bold text-slate-900 shadow-sm sm:size-12'
const choiceLabel = 'grid min-h-10 place-items-center text-balance sm:min-h-12'

export default function StoryDraftOverlay({
  createStory, mediaUploading, setStoryDraft, storyBusy, storyDraft, draftKey = "anonymous",
}: StoryDraftOverlayProps) {
  const trUi = useUiTranslation()

  const [fileError, setFileError] = useState('')
  const fileInput = useRef<HTMLInputElement>(null)
  const mediaChoice = useRef<HTMLButtonElement>(null)
  const mode = storyDraft.kind
  useEffect(() => {
    if (mode === 'choose') mediaChoice.current?.focus({ preventScroll: true })
  }, [mode])
  const pickFile = (file: File) => {
    const error = storyMediaError(file)
    setFileError(error ?? '')
    if (!error) { setGeneration(value => value + 1); setStoryDraft({ kind: 'media', file, storageKey: storyDraft.storageKey }) }
  }
  const [confirmExit, setConfirmExit] = useState(false)
  const [saveError, setSaveError] = useState('')
  const [keys, setKeys] = useState<string[]>([])
  const [generation, setGeneration] = useState(0)
  const resume = async (key: string) => {
    const saved = await loadStoryDraft(key)
    if (saved?.unconfirmed && !window.confirm(trUi('feed.storyUnconfirmedNotice'))) return
    if (saved) { setSaveError(''); setStoryDraft({ ...saved, unconfirmed: false }) }
  }
  const discard = async () => {
    if (storyDraft.storageKey) await deleteStoryDraft(storyDraft.storageKey)
    setStoryDraft(null)
  }
  const requestExit = () => {
    if (storyDraft.kind === 'choose') setStoryDraft(null)
    else setConfirmExit(true)
  }
  const busy = storyBusy || (storyDraft.kind === 'media' && Boolean(mediaUploading))

  if (storyDraft.kind === 'media') {
    return <><input ref={fileInput} hidden type="file" accept={STORY_MEDIA_ACCEPT} onChange={event => { const next = event.target.files?.[0]; event.target.value = ''; if (next) pickFile(next) }} /><StoryComposer key={generation} file={storyDraft.file} busy={busy}
      onPublish={(file, music, editor) => createStory({ file, music }, { ...storyDraft, editor })}
      onBack={() => fileInput.current?.click()}
      onClose={requestExit} onChangeFile={pickFile} fileError={storyDraft.unconfirmed ? trUi('feed.storyUnconfirmedNotice') : fileError} confirmExit={confirmExit} onCancelExit={() => setConfirmExit(false)} onDiscard={discard} onSaveDraft={async draft => { await saveStoryDraft(draftKey, { ...storyDraft, editor: draft }); setStoryDraft(null) }} initialEditor={storyDraft.editor} /></>
  }

  return (
    <ProfileOverlay title={trUi("feed.createStory")} closeLabel={trUi("feed.closeStory")} busy={storyBusy || mediaUploading === 'story'}
      onClose={requestExit}>
      <div className="box-border px-4 pt-4 pb-5 sm:px-6 sm:pt-5 sm:pb-6">
        {storyDraft.kind === 'choose' ? (
          <div className="grid grid-cols-2 gap-3 sm:gap-4" aria-label={trUi("common.ui.chooseStoryType")} role="group">
            <button type="button" className="col-span-2 rounded-lg bg-muted p-3 text-sm" onClick={async () => { try { const found = await listStoryDraftKeys(draftKey); setKeys(found); if (found.length === 1) await resume(found[0]); else if (!found.length) setSaveError('Không có bản nháp.') } catch { setSaveError('Không thể đọc bản nháp.') } }}>{trUi('feed.storyEditor.resumeDraft')}</button>
            {keys.length > 1 && keys.map((key, index) => <button type="button" key={key} onClick={() => void resume(key).catch(() => setSaveError(trUi('feed.storyMediaFailed')))}>{index + 1} · {trUi('common.ui.storyPreview')}</button>)}
            <input ref={fileInput} hidden type="file" accept={STORY_MEDIA_ACCEPT} aria-label={trUi("common.ui.chooseStoryMedia")}
              onChange={event => {
                const selected = event.currentTarget.files?.[0]
                event.currentTarget.value = ''
                if (selected) pickFile(selected)
              }} />
            <button ref={mediaChoice} type="button" className={choiceCard} data-story-background="indigo"
              onClick={() => fileInput.current?.click()}>
              <span className={choiceIcon}><ImagePlus size={22} aria-hidden="true" /></span>
              <span className={choiceLabel}>{trUi('feed.createMediaStory')}</span>
            </button>
            <button type="button" data-story-background="berry" className={choiceCard}
              onClick={() => { setFileError(''); setStoryDraft({ kind: 'text' }) }}>
              <span className={choiceIcon} aria-hidden="true">Aa</span>
              <span className={choiceLabel}>{trUi('feed.createTextStory')}</span>
            </button>
          </div>
        ) : (
          <StoryTextComposer busy={busy} onBack={async input => {
              try {
                if (input.text.trim() || storyDraft.storageKey) await saveStoryDraft(draftKey, { ...storyDraft, input })
                setKeys([])
                setStoryDraft({ kind: 'choose' })
              } catch { setSaveError(trUi('feed.storyTextFailed')) }
            }}
            initial={storyDraft.input} confirmExit={confirmExit} onCancelExit={() => setConfirmExit(false)}
            onDiscard={discard} onSaveDraft={async input => { await saveStoryDraft(draftKey, { ...storyDraft, kind: 'text', input }); setStoryDraft(null) }}
            onPublish={input => createStory(input, { ...storyDraft, input })} />
        )}
        {saveError && <p role="alert">{saveError}</p>}
        {fileError && storyDraft.kind !== 'text' && <p role="alert" className="mt-3 text-sm text-destructive">{fileError}</p>}
      </div>
    </ProfileOverlay>
  )
}