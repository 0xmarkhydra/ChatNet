import { useUiTranslation } from '@/shared/i18n/locale'
import { Fragment, useState, type ReactNode } from 'react'
import { POST_FEELINGS } from '../utils/feelings'
import { checkInDisplayName, checkInMapQuery } from '../utils/publicPostLocation'
import type { PostExtras } from '../utils/postExtras'

type Props = {
  extras: PostExtras
  onAuthorOpen?: (username: string) => void
  taggedNames?: Record<string, string>
  inline?: boolean
  hideLocation?: boolean
}

const action = 'post-extra-action inline max-w-full whitespace-normal border-0 bg-transparent p-0 text-foreground [overflow-wrap:anywhere] text-left hover:underline focus-visible:outline-2 focus-visible:outline-ring disabled:cursor-default disabled:no-underline'

// Keep interactive names inside localized phrases, including languages where the verb follows the name.
function phrase(template: string, marker: string, value: ReactNode) {
  const [before, after] = template.split(marker)
  return <>{before}{value}{after}</>
}

export default function PostExtrasView({ extras, onAuthorOpen, taggedNames, inline = false, hideLocation = false }: Props) {
  const trUi = useUiTranslation()
  const [showAllTags, setShowAllTags] = useState(false)
  const [showFeelingInfo, setShowFeelingInfo] = useState(false)
  const feeling = POST_FEELINGS.find(item => item.id === extras.feelingId)
  const location = hideLocation ? '' : checkInDisplayName(extras.location)
  if (!location && !extras.taggedUsernames.length && !feeling) return null
  const usernames = showAllTags ? extras.taggedUsernames : extras.taggedUsernames.slice(0, 2)
  const feelingLabel = feeling ? trUi(`feed.feeling.${feeling.id}`) : ''
  const names = <>
    {usernames.map((username, index) => (
      <Fragment key={username}>
        {index > 0 && ', '}
        <button type="button" className={action}
          aria-label={trUi('common.ui.viewAtProfile', { v1: username })}
          disabled={!onAuthorOpen} onClick={() => onAuthorOpen?.(username)}>
          <span className="font-semibold">{taggedNames?.[username] || `@${username}`}</span>
        </button>
      </Fragment>
    ))}
    {extras.taggedUsernames.length > 2 && <>{' '}<button type="button" className={action}
      aria-expanded={showAllTags} onClick={() => setShowAllTags(value => !value)}>
      <span className="font-semibold">{showAllTags ? trUi('common.collapse') : trUi('feed.postOtherTags', { count: extras.taggedUsernames.length - 2 })}</span>
    </button></>}
  </>
  return (
    <span className={inline ? 'feed-post-extras m-0 inline font-normal text-muted-foreground wrap-anywhere' : 'feed-post-extras mt-1.25 mb-1.75 block text-ui-label leading-[1.5] text-muted-foreground wrap-anywhere'} aria-label={trUi('common.ui.postExtraInfo')}>
      {inline && ' '}
      {feeling && <>
        <button type="button" className="post-extra-feeling inline cursor-pointer whitespace-normal border-0 bg-transparent p-0 text-left text-inherit focus-visible:outline-2 focus-visible:outline-ring"
          aria-label={trUi('common.ui.viewFeelingNamed', { v1: feelingLabel })} aria-expanded={showFeelingInfo}
          onClick={() => setShowFeelingInfo(value => !value)}>
          <span aria-hidden="true">{feeling.emoji}</span>{' '}
          {phrase(trUi('feed.postFeeling', { feeling: '{feeling}' }), '{feeling}', <strong className="post-extra-feeling-label font-semibold text-foreground">{feelingLabel}</strong>)}
        </button>
        {showFeelingInfo && <span className="text-ui-caption text-muted-foreground" role="status">{' '}{trUi('feed.postFeelingInfo', { feeling: feelingLabel })}</span>}
      </>}
      {location && <>{feeling && ' · '}
        {phrase(trUi('feed.postCheckIn', { place: '{place}' }), '{place}',
          <a className={`${action} font-semibold`} aria-label={trUi('common.ui.viewLocationNamed', { v1: location })}
            href={`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(checkInMapQuery(extras.location))}`}
            target="_blank" rel="noopener noreferrer">{location}</a>)}
      </>}
      {usernames.length > 0 && <>{(feeling || location) && ' · '}{phrase(trUi('feed.postWithTags', { names: '{names}' }), '{names}', names)}</>}
    </span>
  )
}
