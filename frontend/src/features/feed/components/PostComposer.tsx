import { useUiTranslation } from '@/shared/i18n/locale'
import { lazy, Suspense, useCallback, useEffect, useState } from 'react'
import { checkInDisplayName, formatMapCheckIn } from '../utils/publicPostLocation'
const PostMapPicker = lazy(() => import('./PostMapPicker'))
import { LoaderCircle, Globe, MapPin, X } from 'lucide-react'
import NewsfeedCamera from './NewsfeedCamera'
import { useNewsfeedCameraLayout } from '../hooks/useNewsfeedCameraLayout'
import { usePostComposerTextarea } from '../hooks/usePostComposerTextarea'
import { userLabel } from '../../../shared/utils/userLabel'
import { POST_CONTENT_LIMIT, validatePostDraft } from '../utils/postDraftValidation'
import PostTagPicker, { type TaggedFriend } from './PostTagPicker'
import PostFeelingPicker from './PostFeelingPicker'
import PostAudiencePicker from './PostAudiencePicker'
import PostTopicPicker from './PostTopicPicker'
import PostComposerToolbar, { type ComposerTool } from './PostComposerToolbar'
import type { Dispatch, SetStateAction, RefObject, FormEvent } from 'react'
import type { Post } from '../types'
import type { MediaAttachment } from '../../../shared/utils/media'
import UserAvatar from '../../../shared/ui/UserAvatar'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'

function SubmissionWaitHint() {
  const trUi = useUiTranslation()
  const [slow, setSlow] = useState(false)
  useEffect(() => {
    const timer = window.setTimeout(() => setSlow(true), 8000)
    return () => window.clearTimeout(timer)
  }, [])
  return <>{slow ? trUi('feed.composerSlow') : null}</>
}

type Props = {
  name: string
  postTopic?: string[] | null
  setPostTopic?: (value: string[] | null) => void
  popup?: boolean
  cameraFirst?: boolean
  editingPost?: Post | null
  editBusy?: boolean
  displayName?: string
  submitError?: string
  checkInOpen?: boolean
  checkInLocation?: string
  setCheckInLocation?: (location: string) => void
  setCheckInOpen?: (open: boolean) => void
  createPost: (event: FormEvent) => void
  postComposerRef: RefObject<HTMLTextAreaElement | null>
  postBackground: string
  pendingPost: Post | null
  postText: string
  setPostText: (text: string) => void
  taggableFriends: TaggedFriend[]
  taggedFriends: TaggedFriend[]
  setTaggedFriends: Dispatch<SetStateAction<TaggedFriend[]>>
  feelingId: string
  setFeelingId: (id: string) => void
  feedAlbumInputRef: RefObject<HTMLInputElement | null>
  addFeedFiles: (files: File[], capturedAt?: string) => Promise<void>
  postAttachments: MediaAttachment[]
  setPostAttachments: Dispatch<SetStateAction<MediaAttachment[]>>
  mediaUploading: 'chat' | 'feed' | 'story' | 'profile' | null
  uploadProgress?: { loaded: number; total: number } | null
  cancelUpload?: () => void
  showPostBackgrounds: boolean
  setShowPostBackgrounds: Dispatch<SetStateAction<boolean>>
  postVisibility: 'public' | 'friends' | 'private'
  setPostVisibility: (visibility: 'public' | 'friends' | 'private') => void
  setPostBackground: (background: string) => void
}

export default function PostComposer({
  name, popup = false, cameraFirst = false, editingPost, editBusy = false, displayName, submitError,
  postTopic = null, setPostTopic,
  checkInOpen = false, checkInLocation = '', setCheckInLocation, setCheckInOpen,
  createPost, postComposerRef, postBackground, pendingPost, postText, setPostText,
  taggableFriends, taggedFriends, setTaggedFriends, feelingId, setFeelingId,
  feedAlbumInputRef, addFeedFiles,
  postAttachments, setPostAttachments, mediaUploading, uploadProgress, cancelUpload,
  showPostBackgrounds, setShowPostBackgrounds, postVisibility, setPostVisibility, setPostBackground,
}: Props) {
  const trUi = useUiTranslation()

  const [savedTopics, setSavedTopics] = useState<string[]>([])
  const [moreTools, setMoreTools] = useState(false)
  const mobileCamera = useNewsfeedCameraLayout()
  const cameraEnabled = cameraFirst && mobileCamera
  const [cameraOpen, setCameraOpen] = useState(cameraEnabled && !editingPost && !postAttachments.length && !postText.trim() && !checkInOpen)
  const [tagQuery, setTagQuery] = useState('')
  const [feelingPickerOpen, setFeelingPickerOpen] = useState(false)
  const [activeTool, setActiveTool] = useState<ComposerTool | null>(
    checkInOpen ? 'checkin' : showPostBackgrounds ? 'background' : null
  )
  const tagPickerOpen = activeTool === 'tag'
  const cameraVisible = cameraEnabled && cameraOpen && !editingPost
  const removeAttachment = useCallback((index: number) => {
    setPostAttachments(current => current.filter((_, i) => i !== index))
  }, [setPostAttachments])
  // Keep previously chosen post metadata, but show only one tool panel.
  const selectTool = useCallback((tool: ComposerTool) => {
    const next = activeTool === tool ? null : tool
    setActiveTool(next)
    setShowPostBackgrounds(next === 'background')
    setFeelingPickerOpen(next === 'feeling')
    if (next === 'tag') setTagQuery('')
    if (next === 'checkin' && !checkInOpen) setCheckInOpen?.(true)
    // An unfilled check-in is only a draft panel, not a pending required field.
    // Keep an existing location when switching so the post does not lose it.
    if (next !== 'checkin' && checkInOpen && !checkInLocation.trim()) {
      setCheckInOpen?.(false)
    }
  }, [activeTool, setShowPostBackgrounds, checkInOpen, checkInLocation, setCheckInOpen])
  const toggleMore = useCallback(() => setMoreTools(value => !value), [])
  const chooseMedia = useCallback(() => { selectTool('media'); feedAlbumInputRef.current?.click() }, [selectTool, feedAlbumInputRef])
  const chooseBackground = useCallback(() => { selectTool('background'); postComposerRef.current?.focus() }, [selectTool, postComposerRef])
  usePostComposerTextarea(postComposerRef, popup && !cameraVisible, postText, postBackground)

  const { location, contentLength, hasContent, missingLocation, overLimit, needsTopic, invalidTopics } = validatePostDraft({
    caption: postText, checkInOpen, checkInLocation, taggedUsernames: taggedFriends.map(friend => friend.username),
    feelingId, attachmentCount: postAttachments.length, topics: postTopic,
  })
  const isPosting = !!pendingPost || editBusy || mediaUploading === 'feed'
  const publicCheckIn = !editingPost?.communityId && (postTopic !== null || postVisibility === 'public')
  const submitting = !!pendingPost || editBusy
  const submitDisabled = isPosting || !!mediaUploading || overLimit || invalidTopics || missingLocation || !hasContent
  const submitLabel = editBusy ? trUi('feed.storyEditor.saving') : pendingPost ? trUi('feed.posting') : mediaUploading === 'feed' ? trUi('common.processing') : editingPost ? trUi('common.saveChanges') : trUi('feed.publishShort')
  const postAudience = editingPost?.communityId ? <span className="text-xs text-muted-foreground">{trUi('feed.community')}</span> : postTopic !== null ? <span className="inline-flex items-center gap-1 text-xs text-muted-foreground"><Globe size={14} />{trUi('common.public')}</span> : <PostAudiencePicker value={postVisibility} disabled={isPosting} onChange={setPostVisibility} />

  const destination = setPostTopic && !editingPost?.communityId && (
              <select aria-label={trUi('feed.postDestination')} value={postTopic === null ? 'personal' : 'topic'}
                disabled={isPosting || !!editingPost}
                className="post-composer-destination h-7 min-h-0 w-auto max-w-full rounded-md border-0 bg-surface-input px-1.5 py-0 text-xs font-semibold text-foreground shadow-none"
                onChange={event => {
                  if (event.target.value === 'personal') {
                    setSavedTopics(postTopic ?? [])
                    setPostTopic(null)
                  } else {
                    setPostTopic(savedTopics)
                  }
                }}>
                <option value="personal">{trUi('feed.personalDestination')}</option>
                <option value="topic">{trUi('feed.topicDestination')}</option>
              </select>
            )
  if (cameraVisible) return <NewsfeedCamera onWrite={() => setCameraOpen(false)} onSelect={(files, capturedAt) => { setCameraOpen(false); void addFeedFiles(files, capturedAt) }} />

  return (
    <form className={`smart-post-composer flex min-w-0 flex-col gap-3 bg-card ${popup ? 'post-composer-popup max-h-[min(78dvh,48rem)] min-h-0 p-4 sm:px-6 sm:py-5' : 'rounded-xl border border-border p-3'}`} onSubmit={event => { if (submitDisabled) { event.preventDefault(); return } createPost(event) }}>
      <div data-slot={popup ? 'post-composer-scroll' : undefined} className={popup ? 'flex min-h-24 min-w-0 flex-col gap-3 overflow-y-auto' : 'contents'}>
      <div className="grid min-w-0 grid-cols-[auto_minmax(0,1fr)] items-center gap-3">
        <UserAvatar username={name} name={userLabel(displayName, name)} className="size-11 shrink-0 self-avatar" />
        {popup && <div className="flex min-w-0 flex-col items-start gap-1">
          <strong className="max-w-full wrap-anywhere text-sm font-semibold">{displayName || name}</strong>
          <div className="flex flex-wrap items-center gap-2">{destination}{postAudience}</div>
        </div>}
        <textarea ref={postComposerRef}
          className={`col-span-full box-border w-full min-w-0 resize-none overflow-y-hidden border-0 bg-transparent px-0 py-2 text-foreground shadow-none outline-none placeholder:text-muted-foreground ${popup ? 'post-composer-text min-h-24 sm:min-h-32 text-xl leading-relaxed' : 'min-h-16 text-base'} ${postBackground ? 'feed-composer-bg rounded-xl p-5 bg-' + postBackground : ''}`}
          disabled={isPosting}
          aria-label={trUi("feed.postContent")}
          placeholder={trUi("feed.whatThinking")}
          value={postText}
          onChange={event => setPostText(event.target.value)}
          rows={1}
          maxLength={POST_CONTENT_LIMIT}
        />
      </div>
      {setPostTopic && postTopic !== null && !editingPost?.communityId && <PostTopicPicker value={postTopic} showRequired={needsTopic && hasContent} onChange={setPostTopic} disabled={isPosting || !!editingPost} />}
      <input ref={feedAlbumInputRef} className="hidden-media-input" type="file" accept="image/*,video/*" multiple
        aria-label={trUi("common.ui.choosePostMedia")} disabled={isPosting || !!editingPost}
        onChange={event => {
          const files = Array.from(event.currentTarget.files || [])
          event.currentTarget.value = ''
          void addFeedFiles(files)
        }} />
      {activeTool === 'checkin' && checkInOpen && setCheckInLocation && (
        <div className="social-feed-checkin-field">
          <span className="smart-checkin-heading flex items-center justify-between gap-2">
            <strong className="inline-flex items-center gap-1.5"><MapPin size={16} aria-hidden="true" />{trUi("common.ui.tagLocation")}</strong>
            <button type="button" aria-label={trUi("common.ui.removeCheckin")} disabled={isPosting}
              onClick={() => { setCheckInOpen?.(false); setCheckInLocation(''); setActiveTool(null) }}><X size={17} aria-hidden="true" /></button>
          </span>
          {publicCheckIn ? <input type="text" aria-label={trUi("common.ui.checkinPlace")} value={checkInDisplayName(checkInLocation)} maxLength={120}
            onChange={event => setCheckInLocation(event.target.value)}
            placeholder={trUi("common.ui.placeName")} disabled={isPosting} required /> :
            <Suspense fallback={<small>{trUi("discover.loadingMap")}</small>}><PostMapPicker value={checkInLocation} disabled={isPosting} onConfirm={pin => { setCheckInLocation(formatMapCheckIn(pin)); setActiveTool(null) }} /></Suspense>}
          <small>{publicCheckIn ? trUi("feed.publicGpsHint") : trUi("feed.privateGpsHint")}</small>
          {location && <span className="flex min-w-0 max-w-full items-start gap-1 text-xs font-medium text-neutral-600"><MapPin size={14} className="mt-1 shrink-0 text-neutral-500" aria-hidden="true" /><span className="min-w-0 rounded-md bg-neutral-100 px-1.5 py-0.5 line-clamp-2 [overflow-wrap:anywhere]" title={checkInDisplayName(location)}>{checkInDisplayName(location)}</span></span>}
        </div>
      )}
      {activeTool !== 'checkin' && location && <div className="flex min-w-0 max-w-full items-center gap-2 text-sm"><MapPin size={15} className="shrink-0 text-neutral-500" aria-hidden="true" /><span className="min-w-0 max-w-full rounded-md bg-neutral-100 px-1.5 py-0.5 text-neutral-600 line-clamp-2 [overflow-wrap:anywhere]" title={checkInDisplayName(location)}>{checkInDisplayName(location)}</span><button type="button" className="shrink-0" disabled={isPosting} aria-label={trUi("common.ui.removeLocation")} onClick={() => { setCheckInLocation?.(''); setCheckInOpen?.(false) }}><X size={16} /></button></div>}
      {activeTool === 'tag' && (tagPickerOpen || taggedFriends.length > 0) && (
        <PostTagPicker
          tagPickerOpen={tagPickerOpen}
          tagQuery={tagQuery}
          setTagQuery={setTagQuery}
          taggableFriends={taggableFriends}
          taggedFriends={taggedFriends}
          setTaggedFriends={setTaggedFriends}
          disabled={isPosting}
          onClose={() => { setTagQuery(''); setActiveTool(null) }}
        />
      )}
      {activeTool === 'feeling' && (feelingPickerOpen || feelingId) && (
        <PostFeelingPicker
          feelingPickerOpen={feelingPickerOpen}
          feelingId={feelingId}
          disabled={isPosting}
          onClose={() => { setFeelingPickerOpen(false); setActiveTool(null) }}
          onClear={() => { setFeelingId(''); setActiveTool(null) }}
          onSelect={id => { setFeelingId(id); setFeelingPickerOpen(false) }}
        />
      )}
      {postAttachments.length > 0 && (
        <div className="feed-pending-media">
          <MediaAttachmentsView items={postAttachments} pending={!editingPost}
            onRemove={isPosting || !!editingPost ? undefined : removeAttachment} />
          {editingPost && <small className="smart-composer-hint">{trUi('feed.editMediaHint')}</small>}
        </div>
      )}
      {mediaUploading === 'feed' && uploadProgress && (
        <div className="smart-upload-progress" role="status" aria-live="polite">
          <span>{trUi('feed.uploadingMedia', { percent: Math.round(100 * uploadProgress.loaded / Math.max(uploadProgress.total, 1)) })}</span>
          <progress aria-label={trUi("common.ui.mediaProgress")} max={uploadProgress.total} value={uploadProgress.loaded} />
          {cancelUpload && <button type="button" onClick={cancelUpload}>{trUi("common.cancelUpload")}</button>}
        </div>
      )}
      {cameraEnabled && !editingPost && !postAttachments.length && <button type="button" disabled={isPosting} onClick={() => setCameraOpen(true)} className="mx-3 flex min-h-11 items-center justify-center gap-2 rounded-xl bg-primary/10 text-sm font-semibold text-primary">{trUi('feed.cameraCapture')}</button>}
      <div className="flex flex-wrap items-center gap-2 empty:hidden">
        {!popup && <>{destination}{postAudience}</>}
        {showPostBackgrounds && <div className="feed-background-palette" aria-label={trUi("common.ui.choosePostBackground")}>
          {(['', 'violet', 'blue', 'sunset', 'mint', 'night'] as const).map(bg => (
            <button key={bg || 'none'} type="button" className={'feed-palette-dot bg-' + (bg || 'none')}
              disabled={isPosting} aria-pressed={postBackground === bg} aria-label={bg ? trUi(`feed.background.${bg}`) : trUi("common.ui.noBackground")} onClick={() => setPostBackground(bg)}>
              {postBackground === bg ? '✓' : ''}
            </button>
          ))}
        </div>}
      </div>
      {contentLength > 4500 && <p className="smart-composer-count" aria-live="polite">{trUi('feed.characterCount', { count: contentLength, limit: POST_CONTENT_LIMIT })}</p>}
      {overLimit && <p className="smart-composer-error" role="alert">{trUi('feed.contentLimit')}</p>}
      {missingLocation && <p className="smart-composer-hint">{trUi('feed.selectLocationHint')}</p>}
       {submitError && <p className="profile-post-error" role="alert">{submitError}</p>}
      </div>
      <PostComposerToolbar
        isPosting={isPosting} editing={!!editingPost} moreTools={moreTools}
        showPostBackgrounds={showPostBackgrounds} tagPickerOpen={tagPickerOpen} hasTags={taggedFriends.length > 0}
        feelingPickerOpen={feelingPickerOpen} hasFeeling={Boolean(feelingId)}
        canCheckIn={Boolean(setCheckInOpen)} checkInExpanded={activeTool === 'checkin' && checkInOpen} hasLocation={!!location}
        onToggleMore={toggleMore}
        onChooseMedia={chooseMedia}
        onChooseBackground={chooseBackground}
        selectTool={selectTool}
      />
      {(popup || postText.trim() || postAttachments.length > 0 || checkInOpen || taggedFriends.length > 0 || feelingId) && (
        <div className="order-8 flex shrink-0 items-center justify-between gap-3">
          <small aria-live="polite" aria-atomic="true" className="min-w-0 flex-1 text-xs text-muted-foreground">
            {submitting ? <><span className="sr-only">{submitLabel} </span><SubmissionWaitHint /></> : submitError && hasContent ? trUi('feed.composerDraftHint') : !hasContent && trUi('feed.composerEmptyHint')}
          </small>
          <button aria-busy={isPosting} className="post-composer-submit inline-flex min-h-10 w-auto shrink-0 items-center justify-center gap-2 rounded-lg border-0 bg-primary px-7 py-2 text-sm font-semibold text-primary-foreground shadow-none enabled:hover:bg-primary/90 disabled:bg-border disabled:text-muted-foreground" disabled={submitDisabled}>{isPosting && <LoaderCircle size={16} aria-hidden="true" className="motion-safe:animate-spin" />}{submitLabel}</button>
        </div>
      )}
    </form>
  )
}
