import { memo } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Ellipsis, Image as ImageIcon, Palette, UserRoundPlus, Smile, MapPin } from 'lucide-react'

export type ComposerTool = 'media' | 'background' | 'tag' | 'feeling' | 'checkin'

const toolClass = 'post-composer-tool inline-flex min-h-11 min-w-11 shrink-0 items-center justify-center gap-1.5 whitespace-nowrap rounded-lg border-0 bg-transparent px-2 py-1 text-sm font-semibold text-foreground shadow-none enabled:hover:bg-surface-input aria-pressed:bg-surface-input disabled:opacity-50'

type Props = {
  isPosting: boolean
  editing: boolean
  moreTools: boolean
  showPostBackgrounds: boolean
  tagPickerOpen: boolean
  hasTags: boolean
  feelingPickerOpen: boolean
  hasFeeling: boolean
  canCheckIn: boolean
  checkInExpanded: boolean
  hasLocation: boolean
  onToggleMore: () => void
  onChooseMedia: () => void
  onChooseBackground: () => void
  selectTool: (tool: ComposerTool) => void
}

function PostComposerToolbar({ isPosting, editing, moreTools, showPostBackgrounds, tagPickerOpen, hasTags, feelingPickerOpen, hasFeeling, canCheckIn, checkInExpanded, hasLocation, onToggleMore, onChooseMedia, onChooseBackground, selectTool }: Props) {
  const trUi = useUiTranslation()
  return (
      <div className="flex shrink-0 flex-wrap items-center gap-1 border-t border-border pt-3" role="group" aria-label={trUi("feed.addToPost")}>
          <button type="button" className={`${toolClass.replace("bg-transparent", "bg-surface-input").replace("text-foreground", "text-success")} post-composer-media`} disabled={isPosting || editing} data-tooltip={editing ? trUi("common.ui.editMediaDisabled") : trUi("feed.addMedia")} aria-label={trUi("feed.addMedia")}
            onClick={onChooseMedia}><ImageIcon size={18} />{trUi('common.photos')}</button>
          <button type="button" aria-expanded={moreTools} onClick={onToggleMore} className={`${toolClass} post-composer-more sm:hidden`} disabled={isPosting}>
            <Ellipsis size={18} />{trUi('common.more')}
          </button>
          <div className={`basis-full flex-wrap items-center gap-1 sm:contents ${moreTools ? 'flex' : 'hidden'}`}>
          <button type="button" className={toolClass} disabled={isPosting} data-tooltip={trUi("common.ui.chooseTextBackground")} aria-label={trUi("common.ui.textBackground")}
            aria-expanded={showPostBackgrounds} aria-pressed={showPostBackgrounds}
            onClick={onChooseBackground}><Palette size={18} />{trUi('common.ui.textBackground')}</button>
          <button type="button" className={toolClass} disabled={isPosting} data-tooltip={trUi("feed.tagFriends")} aria-label={trUi("feed.tagFriends")}
            aria-expanded={tagPickerOpen} aria-pressed={hasTags}
            onClick={() => selectTool('tag')}><UserRoundPlus size={18} />{trUi('feed.tagFriends')}</button>
          <button type="button" className={toolClass} disabled={isPosting} data-tooltip={trUi("common.ui.feelingPrompt")} aria-label={trUi("common.ui.feeling")}
            aria-expanded={feelingPickerOpen} aria-pressed={hasFeeling}
            onClick={() => selectTool('feeling')}><Smile size={18} />{trUi('common.ui.feeling')}</button>
          {canCheckIn && <button type="button" className={toolClass} disabled={isPosting} data-tooltip={trUi("common.ui.tagLocation")} aria-label={trUi("common.ui.checkIn")}
            aria-expanded={checkInExpanded} aria-pressed={hasLocation}
            onClick={() => selectTool('checkin')}><MapPin size={18} />{trUi('common.location')}</button>}
        </div>
      </div>
  )
}

export default memo(PostComposerToolbar)
