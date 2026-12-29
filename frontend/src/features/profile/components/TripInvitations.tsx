import { Mail } from 'lucide-react'
import { useState } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import UserAvatar from '@/shared/ui/UserAvatar'
import type { ProfileRequest } from '../api/profile'
import { invitationPath, readInvitations, writeTravelResource } from '../api/travelResources'
import { useTravelResources, useTravelMutation } from '../hooks/useTravelResources'
import { SharedStages } from './TravelJournalExtras'
import { PageState } from './TravelResources'

async function displayName(request: ProfileRequest, username: string, signal: AbortSignal) {
  const response = await request('/api/users/' + encodeURIComponent(username) + '/profile', { signal })
  const raw: unknown = response.ok ? await response.json() : null
  return raw && typeof raw === 'object' && 'displayName' in raw && typeof raw.displayName === 'string' && raw.displayName ? raw.displayName : username
}

export function TripInvitations({ request, pendingOnly = false }: { request: ProfileRequest; pendingOnly?: boolean }) {
  const t = useUiTranslation()
  const [selected, setSelected] = useState('')
  const data = useTravelResources(async signal => {
    const invites = await readInvitations(request, signal)
    const names = new Map(await Promise.all([...new Set(invites.map(v => v.owner))].map(async owner => [owner, await displayName(request, owner, signal)] as const)))
    return { items: invites.map(v => ({ ...v, tripId: v.id, id: v.owner + ':' + v.id, ownerName: names.get(v.owner) ?? v.owner })), nextCursor: null }
  })
  const mutation = useTravelMutation(data.reload)
  const pending = data.items.filter(v => !v.accepted)
  const shared = pendingOnly ? [] : data.items.filter(v => v.accepted)
  if (!pending.length && !shared.length) return data.error && !pendingOnly ? <PageState data={data} /> : null
  const answer = (owner: string, id: string, accept: boolean) => void mutation.run(
    signal => writeTravelResource(request, invitationPath(owner, id), accept ? {} : null, signal),
    () => setSelected(''))
  const row = (v: (typeof data.items)[number]) => <li key={v.id} className="grid min-w-0 gap-3 rounded-ui-lg border border-solid border-border-subtle p-3">
    <div className="flex min-w-0 flex-wrap items-center gap-3">
      <UserAvatar username={v.owner} name={v.ownerName} size="md" storyStatus="none" />
      <div className="min-w-40 flex-1">
        <strong dir="auto" className="block truncate text-ui-body">{v.title}</strong>
        <span className="block truncate text-ui-caption text-muted-foreground">{t(v.accepted ? 'profile.tripSharedBy' : 'profile.tripInvitedBy', { name: v.ownerName })}</span>
      </div>
      <div className="flex flex-wrap gap-2">
        {v.accepted
          ? <Button variant="outline" aria-expanded={selected === v.id} onClick={() => setSelected(selected === v.id ? '' : v.id)}>{t('profile.previewItinerary')}</Button>
          : <Button disabled={mutation.busy} onClick={() => answer(v.owner, v.tripId, true)}>{t('profile.travelAccept')}</Button>}
        <Button variant="ghost" disabled={mutation.busy} onClick={() => answer(v.owner, v.tripId, false)}>{t(v.accepted ? 'profile.tripLeave' : 'profile.tripReject')}</Button>
      </div>
    </div>
    {v.accepted && selected === v.id && <SharedStages request={request} invite={{ ...v, id: v.tripId }} />}
  </li>
  return <Dialog>
    <DialogTrigger asChild>
      <Button variant="outline" className="w-fit justify-self-end gap-2">
        <Mail aria-hidden="true" />{t(pending.length ? 'profile.travelInvitations' : 'profile.tripSharedWithYou')}
        {pending.length > 0 && <span className="rounded-full bg-primary px-2 text-ui-caption text-primary-foreground tabular-nums">{pending.length}</span>}
      </Button>
    </DialogTrigger>
    <DialogContent className="max-h-[85dvh] max-w-130 content-start overflow-y-auto rounded-ui-xl">
      <DialogTitle>{t('profile.travelInvitations')}</DialogTitle>
      <DialogDescription className="sr-only">{t('profile.travelInviteHint')}</DialogDescription>
      {pending.length > 0 && <ul className="m-0 grid list-none gap-2 p-0">{pending.map(row)}</ul>}
      {shared.length > 0 && <section className="grid min-w-0 gap-2">
        <h3 className="m-0 text-ui-label font-bold text-muted-foreground">{t('profile.tripSharedWithYou')}</h3>
        <ul className="m-0 grid list-none gap-2 p-0">{shared.map(row)}</ul>
      </section>}
      {mutation.error && <p role="alert" className="m-0">{t('profile.tripWriteFailed')}</p>}
    </DialogContent>
  </Dialog>
}
