import { useUiTranslation } from '@/shared/i18n/locale'
import { useRef, useState } from 'react'
import StoryCreationHub from './StoryCreationHub'
import type { SavedStoryDraft } from './StoryDraftList'
import { ProfileOverlay } from '../../profile'
import type { StoryDraft, TextStoryInput, MediaStoryInput } from '../types'
import StoryComposer from './StoryComposer'
import { saveStoryDraft, deleteStoryDraft } from '../lib/storyDraftStorage'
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

export default function StoryDraftOverlay({
  createStory, mediaUploading, setStoryDraft, storyBusy, storyDraft, draftKey = "anonymous",
}: StoryDraftOverlayProps) {
  const trUi = useUiTranslation()

  const [fileError, setFileError] = useState('')
  const fileInput = useRef<HTMLInputElement>(null)
  const pickFile = (file: File) => {
    const error = storyMediaError(file)
    setFileError(error ?? '')
    if (!error) { setGeneration(value => value + 1); setStoryDraft({ kind: 'media', file, storageKey: storyDraft.storageKey }) }
  }
  const [confirmExit, setConfirmExit] = useState(false)
  const [saveError, setSaveError] = useState('')
  const [generation, setGeneration] = useState(0)
  const resume = (draft: SavedStoryDraft) => {
    if (draft.unconfirmed && !window.confirm(trUi('feed.storyUnconfirmedNotice'))) return
    setSaveError(''); setFileError(''); setStoryDraft({ ...draft, unconfirmed: false })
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

  if (storyDraft.kind === 'choose') {
    return <StoryCreationHub key={draftKey} owner={draftKey} busy={storyBusy || mediaUploading === 'story'}
      onClose={requestExit} onMedia={() => fileInput.current?.click()}
      onText={() => { setFileError(''); setSaveError(''); setStoryDraft({ kind: 'text' }) }}
      onResume={resume}>
      <input ref={fileInput} hidden type="file" accept={STORY_MEDIA_ACCEPT} aria-label={trUi("common.ui.chooseStoryMedia")}
        onChange={event => { const selected = event.currentTarget.files?.[0]; event.currentTarget.value = ''; if (selected) pickFile(selected) }}/>
      {saveError && <p role="alert" className="m-0 text-sm text-destructive">{saveError}</p>}
      {fileError && <p role="alert" className="m-0 text-sm text-destructive">{fileError}</p>}
    </StoryCreationHub>
  }

  return (
    <ProfileOverlay title={trUi("feed.createStory")} closeLabel={trUi("feed.closeStory")} busy={storyBusy || mediaUploading === 'story'}
      onClose={requestExit}>
      <div className="box-border px-4 pt-4 pb-5 sm:px-6 sm:pt-5 sm:pb-6">
        <StoryTextComposer busy={busy} onBack={async input => {
          try {
            if (input.text.trim() || storyDraft.storageKey) await saveStoryDraft(draftKey, { ...storyDraft, input })
            setSaveError('')
            setStoryDraft({ kind: 'choose' })
          } catch { setSaveError(trUi('feed.storyTextFailed')) }
        }}
          initial={storyDraft.input} confirmExit={confirmExit} onCancelExit={() => setConfirmExit(false)}
          onDiscard={discard} onSaveDraft={async input => { await saveStoryDraft(draftKey, { ...storyDraft, kind: 'text', input }); setStoryDraft(null) }}
          onPublish={input => createStory(input, { ...storyDraft, input })} />
        {saveError && <p role="alert" className="text-sm text-destructive">{saveError}</p>}
      </div>
    </ProfileOverlay>
  )
}
