import { memo } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Ellipsis, Images, Camera, Radio, Palette, UserRoundPlus, Smile, MapPin, Compass, Luggage } from 'lucide-react'
import { Button } from '@/shared/ui/button'

export type ComposerTool = 'media' | 'background' | 'tag' | 'feeling' | 'checkin' | 'experience' | 'trip'

const toolClass = 'post-composer-tool size-control-touch min-h-control-touch min-w-control-touch rounded-ui-sm px-0 text-muted-foreground hover:bg-secondary hover:text-foreground aria-pressed:bg-secondary aria-pressed:text-primary sm:size-9 sm:min-h-9 sm:min-w-9'

type Props = {
  isPosting: boolean
  editing: boolean
  moreTools: boolean
  showPostBackgrounds: boolean
  tagPickerOpen: boolean
  hasTags: boolean
  feelingPickerOpen: boolean
  hasFeeling: boolean
  experienceOpen: boolean
  hasExperience: boolean
  tripOpen: boolean
  hasTrip: boolean
  canCheckIn: boolean
  checkInExpanded: boolean
  hasLocation: boolean
  canCamera: boolean
  onToggleMore: () => void
  onChooseMedia: () => void
  onChooseCamera: () => void
  onChooseBackground: () => void
  selectTool: (tool: ComposerTool) => void
}

function PostComposerToolbar({ isPosting, editing, moreTools, showPostBackgrounds, tagPickerOpen, hasTags, feelingPickerOpen, hasFeeling, experienceOpen, hasExperience, tripOpen, hasTrip, canCheckIn, checkInExpanded, hasLocation, canCamera, onToggleMore, onChooseMedia, onChooseCamera, onChooseBackground, selectTool }: Props) {
  const t = useUiTranslation()
  const tools = [
    { Icon: Palette, color: 'text-[var(--soco-violet)]', label: t('common.ui.textBackground'), expanded: showPostBackgrounds, pressed: showPostBackgrounds, action: onChooseBackground },
    { Icon: UserRoundPlus, color: 'text-primary', label: t('feed.tagFriends'), expanded: tagPickerOpen, pressed: hasTags, action: () => selectTool('tag') },
    { Icon: Smile, color: 'text-warning', label: t('common.ui.feeling'), expanded: feelingPickerOpen, pressed: hasFeeling, action: () => selectTool('feeling') },
    { Icon: Compass, color: 'text-primary', label: t('feed.experience'), expanded: experienceOpen, pressed: hasExperience, action: () => selectTool('experience') },
    { Icon: Luggage, color: 'text-primary', label: t('feed.trip'), expanded: tripOpen, pressed: hasTrip, action: () => selectTool('trip') },
    ...(canCheckIn ? [{ Icon: MapPin, color: 'text-composer-location', label: t('common.ui.checkIn'), expanded: checkInExpanded, pressed: hasLocation, action: () => selectTool('checkin') }] : []),
  ]
  return (
    <div className="flex min-w-0 flex-wrap items-center gap-0.5 sm:flex-1 sm:flex-nowrap sm:gap-1" role="group" aria-label={t('feed.addToPost')}>
      <Button variant="ghost" size="icon" className={toolClass + ' post-composer-media'} disabled={isPosting || editing} title={t(editing ? 'common.ui.editMediaDisabled' : 'feed.addMedia')} aria-label={t('feed.addMedia')} onClick={onChooseMedia}><Images className="text-composer-media" size={22} aria-hidden="true" /></Button>
      {canCamera && <Button variant="ghost" size="icon" className={toolClass} disabled={isPosting} title={t('feed.cameraCapture')} aria-label={t('feed.cameraCapture')} onClick={onChooseCamera}><Camera className="text-[var(--soco-teal)]" size={22} aria-hidden="true" /></Button>}
      <Button variant="ghost" size="icon" className={toolClass + ' post-composer-more sm:hidden'} aria-label={t('common.more')} title={t('common.more')} aria-expanded={moreTools} onClick={onToggleMore} disabled={isPosting}><Ellipsis size={22} aria-hidden="true" /></Button>
      <div className={moreTools ? 'absolute bottom-full left-0 z-(--soco-z-dropdown) mb-2 flex w-max max-w-full flex-col rounded-ui-md border border-border bg-card p-1 shadow-md sm:contents' : 'hidden sm:contents'}>
        <Button variant="ghost" size="icon" className={toolClass + ' w-full min-w-0 justify-start gap-2 whitespace-normal px-2 text-left text-destructive opacity-60 cursor-not-allowed hover:bg-transparent hover:text-destructive sm:w-9 sm:justify-center sm:px-0'} aria-disabled="true" title={t('feed.liveUnavailable')} aria-label={t('feed.liveUnavailable')}><Radio className="text-destructive" size={22} aria-hidden="true" /><span className="min-w-0 wrap-anywhere text-xs sm:sr-only">{t('feed.liveUnavailable')}</span></Button>
        {tools.map(({ Icon, color, label, expanded, pressed, action }) => <Button key={label} variant="ghost" size="icon" className={toolClass + ' w-full min-w-0 justify-start gap-2 whitespace-normal px-2 text-left sm:w-9 sm:justify-center sm:px-0'} disabled={isPosting} title={label} aria-label={label} aria-expanded={expanded} aria-pressed={pressed} onClick={() => { if (moreTools) onToggleMore(); action() }}><Icon className={color} size={22} aria-hidden="true" /><span className="min-w-0 wrap-anywhere text-xs sm:sr-only">{label}</span></Button>)}
      </div>
    </div>
  )
}

export default memo(PostComposerToolbar)