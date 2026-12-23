import { useUiTranslation } from '@/shared/i18n/locale'
import type { ProfileJourneyState } from '../hooks/useProfileJourney'
import { profileCardTitleClass, profileRecentClass, profileRecentHeadingClass, profileRecentLinkClass, profileRecentLinkWrapClass } from './profilePageStyles'
import TravelCover from './TravelCover'

type Stop = ProfileJourneyState['stops'][number]

/** One card per destination that has loaded photos, newest first. */
export function placePhotoStops(stops: Stop[]) {
  const withPhotos = stops.filter(stop => stop.photos.length > 0)
  return withPhotos.filter((stop, index) => withPhotos.findIndex(item => item.trip.destination === stop.trip.destination) === index).slice(0, 4)
}

/** Counts are shown only when every post is loaded, otherwise they would be too low. */
export default function ProfilePlacePhotos({ stops, complete, onSelect, onShowAll }: { stops: Stop[]; complete: boolean; onSelect: (tripId: string) => void; onShowAll: () => void }) {
  const t = useUiTranslation()
  return <section className={profileRecentClass} data-slot="profile-place-photos">
    <div className={profileRecentHeadingClass}><h2 className={profileCardTitleClass}>{t('profile.journeyPhotos')}</h2>
      <span className={profileRecentLinkWrapClass}><button type="button" className={profileRecentLinkClass} onClick={onShowAll}>{t('profile.allPhotos')}</button></span>
    </div>
    <div className="grid grid-cols-2 gap-ui-2">
      {placePhotoStops(stops).map(({ trip, photos }) => <button key={trip.id} type="button" onClick={() => onSelect(trip.id)}
        className="grid min-w-0 cursor-pointer content-start gap-0.5 rounded-ui-md border-0 bg-transparent p-0 pb-ui-1 text-left text-foreground focus-visible:outline-2 focus-visible:outline-ring">
        <TravelCover src={photos[0]?.url} className="mb-ui-1 aspect-4/3 w-full rounded-ui-md" />
        <span className="text-ui-body font-semibold wrap-anywhere">{trip.destination}</span>
        {complete && <span className="text-ui-caption text-muted-foreground">{t('profile.journeyPhotoCount', { count: photos.length })}</span>}
      </button>)}
    </div>
  </section>
}
