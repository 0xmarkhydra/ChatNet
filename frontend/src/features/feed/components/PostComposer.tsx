import PlaceSuggestions from './PlaceSuggestions'
import { MapAddressSearch } from '@/shared/ui/MapAddressSearch'
import { useUiTranslation } from '@/shared/i18n/locale'
import { lazy, Suspense, useCallback, useEffect, useState } from 'react'
import { checkInDisplayName, formatMapCheckIn } from '../utils/publicPostLocation'
const PostMapPicker = lazy(() => import('./PostMapPicker'))
import { Check, LoaderCircle, Globe, MapPin, X } from 'lucide-react'
import NewsfeedCamera from './NewsfeedCamera'
import { useNewsfeedCameraLayout } from '../hooks/useNewsfeedCameraLayout'
import { userLabel } from '../../../shared/utils/userLabel'
import { POST_CONTENT_LIMIT, validatePostDraft } from '../utils/postDraftValidation'
import PostTagPicker, { type TaggedFriend } from './PostTagPicker'
import PostFeelingPicker from './PostFeelingPicker'
import PostExperiencePicker from './PostExperiencePicker'
import PostTripPicker from './PostTripPicker'
import PostTripBlock from './PostTripBlock'
import PostAudiencePicker from './PostAudiencePicker'
import PostDestinationPicker from './PostDestinationPicker'
import PostTopicPicker from './PostTopicPicker'
import PostComposerToolbar, { type ComposerTool } from './PostComposerToolbar'
import type { ClipboardEvent, Dispatch, SetStateAction, RefObject, FormEvent } from 'react'
import { filesFromClipboard } from '@/shared/utils/clipboardFiles'
import type { Post } from '../types'
import type { MediaAttachment } from '../../../shared/utils/media'
import { Button } from '@/shared/ui/button'
import UserAvatar from '../../../shared/ui/UserAvatar'
import MediaAttachmentsView from '../../../shared/ui/MediaAttachmentsView'
import { postBackgroundClass } from '../utils/postBackgrounds'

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
  postPlace?: Post['place']
  setPostPlace?: (place: Post['place']) => void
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
  rating?: string
  setRating?: (rating: string) => void
  tip?: string
  setTip?: (tip: string) => void
  trip?: string
  setTrip?: (trip: string) => void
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
  postTopic = null, setPostTopic, postPlace, setPostPlace,
  checkInOpen = false, checkInLocation = '', setCheckInLocation, setCheckInOpen,
  createPost, postComposerRef, postBackground, pendingPost, postText, setPostText,
  taggableFriends, taggedFriends, setTaggedFriends, feelingId, setFeelingId,
  rating = '', setRating, tip = '', setTip, trip = '', setTrip,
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
  const [tripScreenSeen, setTripScreenSeen] = useState(false)
  const [activeTool, setActiveTool] = useState<ComposerTool | null>(
    checkInOpen ? 'checkin' : showPostBackgrounds ? 'background' : null
  )
  const tagPickerOpen = activeTool === 'tag'
  const tripScreen = popup && activeTool === 'trip'
  const cameraVisible = cameraOpen && !editingPost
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
    if (next === 'trip') setTripScreenSeen(true)
    if (next === 'checkin' && !checkInOpen) setCheckInOpen?.(true)
    // An unfilled check-in is only a draft panel, not a pending required field.
    // Keep an existing location when switching so the post does not lose it.
    if (next !== 'checkin' && checkInOpen && !checkInLocation.trim()) {
      setCheckInOpen?.(false)
    }
  }, [activeTool, setShowPostBackgrounds, checkInOpen, checkInLocation, setCheckInOpen])
  const chooseCamera = useCallback(() => { setMoreTools(false); setCameraOpen(true) }, [])
  const toggleMore = useCallback(() => setMoreTools(value => !value), [])
  const chooseMedia = useCallback(() => { selectTool('media'); feedAlbumInputRef.current?.click() }, [selectTool, feedAlbumInputRef])
  const chooseBackground = useCallback(() => { selectTool('background'); postComposerRef.current?.focus() }, [selectTool, postComposerRef])

  const publicCheckIn = !editingPost?.communityId && (postTopic !== null || postVisibility === 'public')
  const { location, contentLength, hasContent, missingLocation, missingPlace, overLimit, needsTopic, invalidTopics } = validatePostDraft({
    caption: postText, checkInOpen, checkInLocation, taggedUsernames: taggedFriends.map(friend => friend.username),
    feelingId, rating, tip, trip, requirePlace: publicCheckIn, attachmentCount: postAttachments.length, topics: postTopic,
  })
  const isPosting = !!pendingPost || editBusy || mediaUploading === 'feed'
  const pasteImages = (event: ClipboardEvent<HTMLFormElement>) => {
    if (event.defaultPrevented || isPosting || editingPost || mediaUploading) return
    const images = filesFromClipboard(event.clipboardData).filter(file => file.type.startsWith('image/'))
    if (!images.length) return
    event.preventDefault()
    void addFeedFiles(images)
  }
  const submitting = !!pendingPost || editBusy
  const submitDisabled = isPosting || !!mediaUploading || overLimit || invalidTopics || missingLocation || missingPlace || !hasContent
  const submitLabel = editBusy ? trUi('feed.storyEditor.saving') : pendingPost ? trUi('feed.posting') : mediaUploading === 'feed' ? trUi('common.processing') : editingPost ? trUi('common.saveChanges') : trUi('feed.publishShort')
  const postAudience = editingPost?.communityId ? <span className="text-xs text-muted-foreground">{trUi('feed.community')}</span> : postTopic !== null ? <span className="inline-flex items-center gap-1 text-xs text-muted-foreground"><Globe size={14} />{trUi('common.public')}</span> : <PostAudiencePicker value={postVisibility} disabled={isPosting} onChange={setPostVisibility} />

  const destination = setPostTopic && !editingPost?.communityId && (
    <PostDestinationPicker value={postTopic === null ? 'personal' : 'topic'}
      disabled={isPosting || !!editingPost}
      onChange={value => {
        if (value === 'personal') {
          setSavedTopics(postTopic ?? [])
          setPostTopic(null)
        } else {
          setPostTopic(savedTopics)
        }
      }} />
  )
  if (cameraVisible) return <NewsfeedCamera onWrite={() => setCameraOpen(false)} onSelect={(files, capturedAt) => { setCameraOpen(false); void addFeedFiles(files, capturedAt) }} />

  return (
    <form className={`smart-post-composer flex min-w-0 flex-col gap-3 bg-card ${popup ? 'post-composer-popup max-h-[min(78dvh,48rem)] min-h-0 p-4 sm:p-5' : 'rounded-xl border border-border p-3'}`} onPaste={pasteImages} onSubmit={event => { if (submitDisabled) { event.preventDefault(); return } createPost(event) }}>
      <div inert={tripScreen} className="contents">
      <div data-slot={popup ? 'post-composer-scroll' : undefined} className={popup ? 'flex min-h-0 min-w-0 flex-col gap-3 overflow-y-auto overscroll-y-contain' : 'contents'}>
      <div className="grid min-w-0 grid-cols-[auto_minmax(0,1fr)] items-center gap-3">
        <UserAvatar username={name} name={userLabel(displayName, name)} className="size-10 shrink-0 self-avatar" />
        {popup && <div className="flex min-w-0 flex-col items-start gap-1">
          <strong className="max-w-full wrap-anywhere text-sm font-semibold">{displayName || name}</strong>
          <div className="flex min-w-0 max-w-full flex-wrap items-center gap-2">{destination}{postAudience}</div>
        </div>}
        <textarea ref={postComposerRef}
          className={`col-span-full box-border w-full min-w-0 resize-none border-0 bg-transparent shadow-none outline-none ${!postBackground ? 'placeholder:text-muted-foreground' : postBackground === 'violet' || postBackground === 'night' ? 'placeholder:text-white placeholder:opacity-100' : 'placeholder:text-black placeholder:opacity-100'} ${popup ? 'post-composer-text h-38 overflow-y-auto overscroll-y-contain text-base leading-normal focus-visible:ring-0 focus-visible:shadow-none' : 'min-h-16 overflow-y-auto text-base'} ${postBackground ? 'feed-composer-bg rounded-[--spacing(3.5)] p-3.75 ' + postBackgroundClass(postBackground) : 'px-0 py-2 text-foreground'}`}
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
        <div className="social-feed-checkin-field app-mobile:my-2 flex flex-col gap-2 rounded-ui-md border border-solid border-border-subtle bg-surface-input px-3.75 py-3 text-ui-label focus-within:border-primary/50 focus-within:ring-3 focus-within:ring-primary/10 [&_input]:min-h-10">
          <span className="smart-checkin-heading flex items-center justify-between gap-2">
            <strong className="inline-flex items-center gap-1.5 text-ui-label font-[710] text-foreground"><MapPin size={16} aria-hidden="true" />{trUi("common.ui.tagLocation")}</strong>
            <button type="button" className="inline-grid min-h-8 min-w-8 place-items-center rounded-lg border-0 bg-transparent text-muted-foreground hover:bg-secondary" aria-label={trUi("common.ui.removeCheckin")} disabled={isPosting}
              onClick={() => { setCheckInOpen?.(false); setCheckInLocation(''); setPostPlace?.(undefined); setActiveTool(null) }}><X size={17} aria-hidden="true" /></button>
          </span>
          {publicCheckIn && <MapAddressSearch disabled={isPosting} onSelect={pin => {
            const label = [pin.name, pin.address].filter(Boolean).join(', ')
            setPostPlace?.(undefined)
            setCheckInLocation(formatMapCheckIn({ ...pin, name: label }))
          }} />}
          {publicCheckIn ? <input data-slot="checkin-input" className="box-border min-h-10 w-full rounded-none border-0 bg-transparent p-0 text-foreground shadow-none outline-none" type="text" aria-label={trUi("common.ui.checkinPlace")} value={checkInDisplayName(checkInLocation)} maxLength={120}
            onChange={event => { setPostPlace?.(undefined); setCheckInLocation(event.target.value) }}
            placeholder={trUi("common.ui.placeName")} disabled={isPosting} required /> :
            <Suspense fallback={<small className="text-[0.6875rem] leading-[1.35] text-muted-foreground">{trUi("discover.loadingMap")}</small>}><PostMapPicker value={checkInLocation} disabled={isPosting} onConfirm={pin => { setPostPlace?.(undefined); setCheckInLocation(formatMapCheckIn(pin)); setActiveTool(null) }} /></Suspense>}
          {publicCheckIn && setPostPlace && (postPlace && postPlace.name === checkInLocation
            ? <small className="text-[0.6875rem] leading-[1.35] text-muted-foreground">{trUi('discover.placeLinked')}</small>
            : <PlaceSuggestions key={checkInLocation} query={checkInLocation} disabled={isPosting}
                onSelect={place => { setCheckInLocation(place.name); setPostPlace(place) }} />)}
          <small className="text-[0.6875rem] leading-[1.35] text-muted-foreground">{publicCheckIn ? trUi("feed.publicGpsHint") : trUi("feed.privateGpsHint")}</small>
          {location && <span className="flex min-w-0 max-w-full items-start gap-1 text-xs font-medium text-neutral-600"><MapPin size={14} className="mt-1 shrink-0 text-neutral-500" aria-hidden="true" /><span className="min-w-0 rounded-md bg-neutral-100 px-1.5 py-0.5 line-clamp-2 [overflow-wrap:anywhere]" title={checkInDisplayName(location)}>{checkInDisplayName(location)}</span></span>}
        </div>
      )}
      {activeTool !== 'checkin' && location && <div className="flex min-w-0 max-w-full items-center gap-2 text-sm"><MapPin size={15} className="shrink-0 text-neutral-500" aria-hidden="true" /><span className="min-w-0 max-w-full rounded-md bg-neutral-100 px-1.5 py-0.5 text-neutral-600 line-clamp-2 [overflow-wrap:anywhere]" title={checkInDisplayName(location)}>{checkInDisplayName(location)}</span><button type="button" className="shrink-0" disabled={isPosting} aria-label={trUi("common.ui.removeLocation")} onClick={() => { setCheckInLocation?.(''); setPostPlace?.(undefined); setCheckInOpen?.(false) }}><X size={16} /></button></div>}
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
      {activeTool === 'experience' && setRating && setTip && (
        <PostExperiencePicker
          rating={rating} tip={tip} hasLocation={Boolean(location)} placeRequired={publicCheckIn} onAddPlace={setCheckInOpen ? () => selectTool('checkin') : undefined} disabled={isPosting}
          onRating={setRating} onTip={setTip}
          onClear={() => { setRating(''); setTip(''); setActiveTool(null) }}
        />
      )}
      {activeTool === 'trip' && setTrip && !popup && (
        <PostTripPicker owner={name} value={trip} disabled={isPosting} onChange={setTrip}
          onClear={() => { setTrip(''); setActiveTool(null) }} />
      )}
      {trip && setTrip && (popup || activeTool !== 'trip') && <PostTripBlock trip={trip} author={name} onRemove={isPosting ? undefined : () => setTrip('')} />}
      {postAttachments.length > 0 && (
        <div className="feed-pending-media">
          <MediaAttachmentsView items={postAttachments} pending={!editingPost}
            onRemove={isPosting || !!editingPost ? undefined : removeAttachment} />
          {editingPost && <small className="smart-composer-hint mx-0 my-1 text-[length:var(--text-xs)] leading-normal text-muted-foreground">{trUi('feed.editMediaHint')}</small>}
        </div>
      )}
      {mediaUploading === 'feed' && uploadProgress && (
        <div className="smart-upload-progress flex flex-wrap items-center gap-2.25 rounded-[--spacing(2.5)] bg-secondary px-3 py-2.5 text-[length:var(--text-xs)] text-primary" role="status" aria-live="polite">
          <span>{trUi('feed.uploadingMedia', { percent: Math.round(100 * uploadProgress.loaded / Math.max(uploadProgress.total, 1)) })}</span>
          <progress className="min-w-20 flex-[1_1_120px] accent-primary" aria-label={trUi("common.ui.mediaProgress")} max={uploadProgress.total} value={uploadProgress.loaded} />
          {cancelUpload && <button type="button" className="border-0 bg-transparent text-primary" onClick={cancelUpload}><span className="font-semibold">{trUi("common.cancelUpload")}</span></button>}
        </div>
      )}
      <div className="flex flex-wrap items-center gap-2 empty:hidden">
        {!popup && <>{destination}{postAudience}</>}
        {showPostBackgrounds && <div className="feed-background-palette flex max-w-full flex-wrap items-center gap-2 p-1" aria-label={trUi("common.ui.choosePostBackground")}>
          {(['', 'violet', 'blue', 'sunset', 'mint', 'night'] as const).map(bg => (
            <button key={bg || 'none'} type="button" className={'feed-palette-dot grid size-9 shrink-0 box-border place-items-center rounded-full border-2 border-card p-0 ring-1 ring-border aria-pressed:ring-primary focus-visible:outline-2 focus-visible:outline-ring focus-visible:outline-offset-0 disabled:opacity-50 max-sm:size-11 ' + postBackgroundClass(bg || 'none')}
              disabled={isPosting} aria-pressed={postBackground === bg} aria-label={bg ? trUi(`feed.background.${bg}`) : trUi("common.ui.noBackground")} onClick={() => setPostBackground(bg)}>
              {postBackground === bg && <Check size={16} strokeWidth={2.5} aria-hidden="true" />}
            </button>
          ))}
        </div>}
      </div>
      {contentLength > 4500 && <p className="smart-composer-count m-0 text-right text-[length:var(--text-xs)] text-muted-foreground" aria-live="polite">{trUi('feed.characterCount', { count: contentLength, limit: POST_CONTENT_LIMIT })}</p>}
      {overLimit && <p className="smart-composer-error mx-0 my-1 text-[length:var(--text-xs)] leading-normal text-danger" role="alert">{trUi('feed.contentLimit')}</p>}
      {missingLocation && <p className="smart-composer-hint mx-0 my-1 text-[length:var(--text-xs)] leading-normal text-muted-foreground">{trUi('feed.selectLocationHint')}</p>}
       {submitError && <p className="profile-post-error m-0 text-ui-body text-danger" role="alert">{submitError}</p>}
      </div>
      <div className="relative flex shrink-0 flex-wrap items-center justify-between gap-2 border-t border-border pt-2 sm:flex-nowrap">
      <PostComposerToolbar
        onChooseCamera={chooseCamera}
        canCamera={!editingPost}
        isPosting={isPosting} editing={!!editingPost} moreTools={moreTools}
        showPostBackgrounds={showPostBackgrounds} tagPickerOpen={tagPickerOpen} hasTags={taggedFriends.length > 0}
        feelingPickerOpen={feelingPickerOpen} hasFeeling={Boolean(feelingId)}
        experienceOpen={activeTool === 'experience'} hasExperience={Boolean(rating || tip.trim())}
        tripOpen={activeTool === 'trip'} hasTrip={Boolean(trip)}
        canCheckIn={Boolean(setCheckInOpen)} checkInExpanded={activeTool === 'checkin' && checkInOpen} hasLocation={!!location}
        onToggleMore={toggleMore}
        onChooseMedia={chooseMedia}
        onChooseBackground={chooseBackground}
        selectTool={selectTool}
      />
      {(popup || postText.trim() || postAttachments.length > 0 || checkInOpen || taggedFriends.length > 0 || feelingId || rating || tip.trim() || trip) && (
        <div className="flex shrink-0 items-center gap-2">
          <Button type="submit" size="sm" aria-busy={isPosting} className="post-composer-submit h-control-touch px-3 text-sm sm:h-control-sm sm:px-5 disabled:bg-secondary disabled:text-muted-foreground disabled:opacity-100" disabled={submitDisabled}>{isPosting && <LoaderCircle size={16} aria-hidden="true" className="motion-safe:animate-spin" />}{submitLabel}</Button>
        </div>
      )}
      </div>
      {(submitting || (submitError && hasContent)) && <small aria-live="polite" aria-atomic="true" className="text-xs text-muted-foreground empty:hidden">{submitting ? <><span className="sr-only">{submitLabel} </span><SubmissionWaitHint /></> : trUi('feed.composerDraftHint')}</small>}
      </div>
      {popup && setTrip && (
        <div inert={!tripScreen} aria-hidden={!tripScreen}
          className={'absolute inset-0 z-10 flex min-h-0 flex-col bg-card pt-[env(safe-area-inset-top)] shadow-lg transition-[translate,visibility] duration-(--soco-motion-sheet) ease-(--soco-motion-ease) motion-reduce:transition-none ' + (tripScreen ? 'visible translate-x-0' : 'invisible translate-x-full rtl:-translate-x-full')}>
          {tripScreenSeen && <PostTripPicker screen open={tripScreen} owner={name} value={trip} disabled={isPosting}
            onChange={next => { setTrip(next); setActiveTool(null) }} onClear={() => { setActiveTool(null); postComposerRef.current?.focus() }} />}
        </div>
      )}

    </form>
  )
}