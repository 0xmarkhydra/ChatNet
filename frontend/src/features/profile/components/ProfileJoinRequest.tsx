import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import UserAvatar from '@/shared/ui/UserAvatar'
import type { JoinRequest, JoinStatus } from '../api/travelSocialTypes'
import type { TravelSocialState } from '../hooks/useTravelSocial'

const pathOf = (request: JoinRequest) => `/join-requests/${request.tripId}/${encodeURIComponent(request.username)}` as const

/** The latest answer, which can be undone, above the next request that needs one. */
export default function ProfileJoinRequest({ social }: { social: TravelSocialState }) {
  const t = useUiTranslation()
  const requests = social.data?.joinRequests ?? []
  const answered = requests.find(item => item.status !== 'pending')
  const pending = requests.find(item => item.status === 'pending')
  if (!answered && !pending) return null
  const name = (request: JoinRequest) => request.displayName || request.username
  const answer = (request: JoinRequest, status: JoinStatus) => void social.change({ path: pathOf(request), body: { status } })
  const details = pending && [pending.mutualFriend && t('profile.joinMutual', { name: pending.mutualFriend }), t('profile.joinTrip', { trip: pending.tripTitle })].filter(Boolean).join(' · ')
  return <section aria-label={t('profile.joinRequests')} className="grid min-w-0 gap-ui-2 rounded-ui-xl border border-solid border-border-subtle py-2.5 pr-ui-3 pl-ui-4 text-ui-body">
    <div className={answered ? "flex min-w-0 flex-wrap items-center gap-ui-3" : "contents"}>
      <p role="status" className={answered ? "m-0 min-w-0 flex-1 basis-40 wrap-anywhere" : "sr-only"}>{answered && t(answered.status === 'accepted' ? 'profile.joinAccepted' : 'profile.joinLater', { name: name(answered), trip: answered.tripTitle })}</p>
      {answered && <span className="font-semibold"><Button size="lg" variant="secondary" className="px-ui-4" disabled={social.busy} onClick={() => answer(answered, 'pending')}>{t('common.undo')}</Button></span>}
    </div>
    {pending && <div className="flex min-w-0 flex-wrap items-center gap-ui-3">
      <UserAvatar storyStatus="none" username={pending.username} name={name(pending)} className="size-11 shrink-0 rounded-full" />
      <p className="m-0 min-w-0 flex-1 basis-40 wrap-anywhere">
        <strong className="block font-semibold text-foreground">{t('profile.joinWants', { name: name(pending) })}</strong>
        <span className="text-muted-foreground">{details}</span>
      </p>
      <span className="flex gap-ui-2 font-semibold app-mobile:basis-full app-mobile:[&>button]:flex-1">
        <Button size="lg" className="px-ui-4" disabled={social.busy} onClick={() => answer(pending, 'accepted')}>{t('profile.joinAccept')}</Button>
        <Button size="lg" variant="secondary" className="px-ui-4" disabled={social.busy} onClick={() => answer(pending, 'later')}>{t('common.later')}</Button>
      </span>
    </div>}
    {requests.some(request => social.failed === pathOf(request)) && <p role="alert" className="m-0 text-ui-label text-destructive">{t('profile.socialFailed')}</p>}
  </section>
}
