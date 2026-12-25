import { useState, type ReactNode } from 'react'
import { Plus, Trash2 } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'
import type { TravelSocialState } from '../hooks/useTravelSocial'
import { daysLeft } from '../utils/journeyStops'
import { profileCardTitleClass, profileRecentClass } from './profilePageStyles'

export const NEXT_POLL_ID = 'profile-next-poll'
const MAX_PLACES = 4
const DURATIONS = [3, 7, 14]
const fieldClass = 'box-border min-h-control-touch w-full min-w-0 rounded-ui-md border border-solid border-border bg-card px-ui-3 text-foreground'

function PollForm({ social, onClose }: { social: TravelSocialState; onClose: () => void }) {
  const t = useUiTranslation()
  const [places, setPlaces] = useState(['', ''])
  const [days, setDays] = useState(DURATIONS[0])
  const filled = places.map(place => place.trim()).filter(Boolean)
  const duplicate = new Set(filled.map(place => place.toLowerCase())).size !== filled.length
  return <form className="mt-ui-3 grid gap-ui-2 text-ui-body" onSubmit={event => {
    event.preventDefault()
    void social.change({ path: '/poll', body: { places: filled, days } }).then(saved => { if (saved) onClose() })
  }}>
    {places.map((place, index) => <input key={index} className={fieldClass} value={place} maxLength={80} disabled={social.busy}
      aria-label={t('profile.pollPlace', { number: index + 1 })} placeholder={t('profile.pollPlace', { number: index + 1 })}
      onChange={event => setPlaces(places.map((old, at) => at === index ? event.target.value : old))} />)}
    {places.length < MAX_PLACES && <Button type="button" variant="ghost" size="lg" className="justify-self-start px-ui-2 text-primary" disabled={social.busy} onClick={() => setPlaces([...places, ''])}><Plus size={17} aria-hidden="true" />{t('profile.pollAddPlace')}</Button>}
    <label className="grid gap-ui-1 text-ui-label text-muted-foreground">{t('profile.pollDuration')}
      <select className={fieldClass} value={days} disabled={social.busy} onChange={event => setDays(Number(event.target.value))}>
        {DURATIONS.map(value => <option key={value} value={value}>{t('profile.pollDurationDays', { count: value })}</option>)}
      </select>
    </label>
    {duplicate && <p role="alert" className="m-0 text-ui-label text-destructive">{t('profile.pollDuplicate')}</p>}
    <div className="flex flex-wrap justify-end gap-ui-2 font-semibold">
      <Button type="button" size="lg" variant="secondary" disabled={social.busy} onClick={onClose}>{t('common.cancel')}</Button>
      <Button type="submit" size="lg" disabled={social.busy || duplicate || filled.length < 2}>{t('profile.pollStart')}</Button>
    </div>
  </form>
}

/** Owners see results and can turn the leader into a draft; friends see results once they have voted. */
export default function ProfileNextPoll({ social, visitorOf, className, createTrip }: {
  social: TravelSocialState; visitorOf?: string; className?: string
  /** Trip creation for the place the owner decided on. */
  createTrip?: (destination: string) => ReactNode
}) {
  const t = useUiTranslation()
  const [creating, setCreating] = useState(false)
  const [confirming, setConfirming] = useState(false)
  const owner = visitorOf === undefined
  const { data } = social
  const poll = data?.poll
  if (!data && !(owner && social.loadFailed)) return null
  if (!poll && !owner) return null
  const title = owner ? t('profile.pollTitle') : t('profile.pollTitleVisitor', { name: visitorOf })
  const failed = social.failed && ['/poll', '/draft', '/vote'].includes(social.failed) && <p role="alert" className="mt-ui-2 mb-0 text-ui-label text-destructive">{t('profile.socialFailed')}</p>
  if (!poll) return <section id={NEXT_POLL_ID} className={cn(profileRecentClass, className)}>
    <h2 className={cn(profileCardTitleClass, 'm-0')}>{title}</h2>
    {!data ? <>
      <p role="alert" className="mt-ui-1 mb-ui-3 text-ui-body text-muted-foreground">{t('profile.travelUnavailable')}</p>
      <Button size="lg" variant="outline" onClick={social.retry}>{t('common.retry')}</Button>
    </> : creating ? <PollForm social={social} onClose={() => setCreating(false)} /> : <>
      <p className="mt-ui-1 mb-ui-3 text-ui-body text-muted-foreground">{t('profile.pollIntro')}</p>
      <div className="text-ui-body font-semibold"><Button size="lg" variant="secondary" className="w-full" onClick={() => setCreating(true)}><Plus size={18} aria-hidden="true" />{t('profile.pollCreate')}</Button></div>
    </>}
    {failed}
  </section>

  const count = (votes: number | null) => votes ?? 0
  const total = poll.options.reduce((sum, option) => sum + count(option.votes), 0)
  const leader = poll.options.reduce((best, option) => count(option.votes) > count(best.votes) ? option : best)
  const draft = poll.options.find(option => option.id === poll.draft)
  const revealed = poll.options.every(option => option.votes !== null)
  return <section id={NEXT_POLL_ID} className={cn(profileRecentClass, className)}>
    <div className="flex items-center justify-between gap-ui-2">
      <h2 className={cn(profileCardTitleClass, 'm-0 min-w-0 wrap-anywhere')}>{title}</h2>
      {owner && !confirming && <Button size="icon" variant="ghost" className="-my-ui-2 size-control-touch shrink-0 text-muted-foreground" aria-label={t('profile.pollDelete')} disabled={social.busy} onClick={() => setConfirming(true)}><Trash2 size={17} aria-hidden="true" /></Button>}
    </div>
    {confirming && <div className="my-ui-2 flex flex-wrap items-center justify-end gap-ui-2 text-ui-body">
      <p className="m-0 basis-full">{t('profile.pollDeleteConfirm')}</p>
      <Button size="lg" variant="secondary" disabled={social.busy} onClick={() => setConfirming(false)}>{t('common.cancel')}</Button>
      <Button size="lg" variant="destructive" disabled={social.busy} onClick={() => void social.change({ path: '/poll', body: null }).then(() => setConfirming(false))}>{t('profile.pollDelete')}</Button>
    </div>}
    <p className="mt-ui-1 mb-3.5 text-ui-body text-muted-foreground">{revealed
      ? t('profile.pollVotes', { count: total }) + ' · ' + (poll.open ? t('profile.pollDays', { count: daysLeft(poll.endsAt) }) : t('profile.pollClosed'))
      : t('profile.pollHint')}</p>
    <div className="grid gap-ui-2 text-ui-body">
      {poll.options.map(option => {
        const chosen = poll.myVote === option.id
        const strong = owner ? total > 0 && option.id === (draft ?? leader).id : chosen
        const rowClass = cn('relative flex min-h-11.5 w-full min-w-0 items-center gap-2.5 overflow-hidden rounded-ui-md border-2 border-solid border-transparent bg-secondary px-3 text-left text-foreground', chosen && 'border-primary')
        const row = <>
          <span aria-hidden="true" className={cn('absolute inset-y-0 left-0', strong ? 'bg-primary/25' : 'bg-primary/10')} style={{ width: total ? Math.round(count(option.votes) / total * 100) + '%' : 0 }} />
          <span className="relative min-w-0 flex-1 font-semibold wrap-anywhere">{option.place}</span>
          <span className="relative shrink-0 text-muted-foreground tabular-nums">{option.votes === null ? t('profile.pollChoose') : t('profile.pollCount', { count: option.votes })}</span>
        </>
        return owner || !poll.open ? <div key={option.id} className={rowClass}>{row}</div>
          : <button key={option.id} type="button" aria-pressed={chosen} disabled={social.busy} className={rowClass + ' cursor-pointer focus-visible:outline-2 focus-visible:outline-ring'}
            onClick={() => void social.change({ path: '/vote', body: { option: chosen ? null : option.id } })}>{row}</button>
      })}
    </div>
    {owner && (total > 0 || draft) && <div className="mt-ui-3 grid gap-ui-2 text-ui-body font-semibold">{draft && createTrip?.(draft.place)}<Button size="lg" variant={draft ? 'secondary' : 'default'} disabled={social.busy} className="h-auto min-h-control-touch w-full whitespace-normal"
      onClick={() => void social.change({ path: '/draft', body: { option: draft ? null : leader.id } })}>
      {draft ? t('profile.pollDrafted', { place: draft.place }) : t('profile.pollDecide', { place: leader.place })}
    </Button></div>}
    {failed}
  </section>
}
