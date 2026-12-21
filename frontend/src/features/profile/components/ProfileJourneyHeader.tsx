import { Eye, User, ArrowUpRight } from 'lucide-react'
import { Link, useInRouterContext } from 'react-router-dom'
import { Button } from '@/shared/ui/button'
import { useUiTranslation } from '@/shared/i18n/locale'
import ProfileTravelManager from './ProfileTravelManager'
import type { ProfileRequest } from '../api/profile'
import type { TravelPassportState } from '../hooks/useTravelPassport'
type Props = {
  username: string
  passport: TravelPassportState
  request?: ProfileRequest
  sessionKey?: string
  preview?: boolean
  onPreview?: (next: boolean) => void
}
export default function ProfileJourneyHeader({
  username,
  passport,
  request,
  sessionKey,
  preview,
  onPreview,
}: Props) {
  const t = useUiTranslation()
  const router = useInRouterContext()
  return (
    <header className="flex min-w-0 flex-wrap items-center justify-between gap-2 border-b border-border-subtle pb-3">
      <h2 className="m-0 text-ui-section font-bold">{t('profile.travelJourney')}</h2>
      {onPreview && (
        <div className="flex shrink-0 items-center gap-1.5 md:gap-3">
          {!preview && router && (
            <Link
              to="/travel"
              aria-label={t('profile.journeyOpen')}
              title={t('profile.journeyOpen')}
              className="inline-flex size-control-touch items-center justify-center rounded-ui-md text-primary hover:bg-accent"
            >
              <ArrowUpRight size={19} />
            </Link>
          )}
          {!preview && (
            <ProfileTravelManager
              compact
              sessionKey={sessionKey}
              request={request}
              username={username}
              passport={passport}
            />
          )}
          <Button
            type="button"
            variant="ghost"
            className="min-h-control-touch min-w-control-touch gap-1.5 rounded-ui-md bg-accent px-2 text-ui-caption font-semibold text-primary md:px-4 md:text-ui-label"
            onClick={() => onPreview(!preview)}
          >
            {preview ? <User /> : <Eye />}
            <span className="sr-only sm:not-sr-only">
              {t(preview ? 'profile.journeyOwner' : 'profile.journeyVisitor')}
            </span>
          </Button>
        </div>
      )}
    </header>
  )
}
