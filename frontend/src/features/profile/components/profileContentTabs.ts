import { useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'

export type ProfileContentTab = 'travel' | 'places' | 'posts' | 'image' | 'video' | 'about' | 'friends'

const definitions: { id: ProfileContentTab; key: UiCopyKey }[] = [
  { id: 'posts', key: 'discover.posts' },
  { id: 'image', key: 'common.photos' },
  { id: 'video', key: 'common.ui.video' },
  { id: 'about', key: 'common.about' },
  { id: 'friends', key: 'contacts.friends' },
]

// Never expose the owner's private contacts in a visitor profile.
export function useProfileContentTabs({ about = false, friends = false, travel }: { about?: boolean; friends?: boolean; travel?: 'owner' | 'visitor' } = {}) {
  const t = useUiTranslation()
  const [posts, ...rest] = definitions.filter(({ id }) => (id !== 'about' || about) && (id !== 'friends' || friends))
    .map(({ id, key }) => ({ id, label: t(key) }))
  if (!travel) return [posts, ...rest]
  return [posts, { id: 'travel' as const, label: t('profile.travelJourney') }, ...(travel === 'visitor' ? [{ id: 'places' as const, label: t('profile.travelPlaces') }] : []), ...rest]
}
