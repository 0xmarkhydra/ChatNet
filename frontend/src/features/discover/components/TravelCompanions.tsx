import DiscoverSearch from './DiscoverSearch'
import DiscoverLoading from './DiscoverLoading'
import { useState } from 'react'
import { Link } from 'react-router-dom'
import { CalendarDays, MapPin, UsersRound } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { formatUiDate, useUiLocale, useUiTranslation } from '@/shared/i18n/locale'
import UserAvatar from '@/shared/ui/UserAvatar'
import type { DiscoverSectionProps } from '../types'
import { readCompanions } from '../api/socialDiscovery'
import { useSocialPage } from '../hooks/useSocialPage'

type Props=Pick<DiscoverSectionProps,'request'|'friendRelationship'|'friendActionBusy'|'actOnFriend'>
export default function TravelCompanions({request,friendRelationship,friendActionBusy,actOnFriend}:Props) {
  const t=useUiTranslation()
  const locale=useUiLocale()
  const [term,setTerm]=useState('')
  const page=useSocialPage(request,term,readCompanions)
  const date=(value:string)=>formatUiDate(value,locale,{dateStyle:'medium',timeZone:'UTC'})
  return <section aria-labelledby="companion-heading" className="grid min-w-0 gap-4">
    <header className="grid min-w-0 gap-3 rounded-ui-lg border border-border bg-card p-4">
      <h2 id="companion-heading" className="flex items-center gap-2 text-ui-subtitle font-semibold"><UsersRound className="text-primary"/>{t('discover.companions')}</h2>
      <p className="text-ui-label text-muted-foreground">{t('discover.companionHint')}</p>
      <DiscoverSearch label="discover.destinationSearch" value={term} onChange={setTerm}/>
    </header>
    <div className="grid min-w-0 grid-cols-[repeat(auto-fill,minmax(min(100%,17rem),1fr))] gap-3">
      {page.items.map(person=>{
        const relationship=friendRelationship(person.id)
        const user={id:person.id,username:person.username,displayName:person.displayName,online:false}
        const profile='/users/'+encodeURIComponent(person.username)
        return <article key={person.id} className="flex min-w-0 flex-col gap-3 rounded-ui-lg border border-border bg-card p-4 shadow-ui-sm">
          <Link to={profile} className="flex min-w-0 items-center gap-3 text-foreground no-underline hover:underline">
            <UserAvatar className="size-11 shrink-0" username={person.username} name={person.displayName || person.username}/>
            <span className="min-w-0"><strong className="block truncate">{person.displayName || person.username}</strong><small className="block truncate text-muted-foreground">@{person.username}</small></span>
          </Link>
          <strong className="flex items-center gap-2 wrap-anywhere text-primary"><MapPin className="shrink-0" size={17}/>{person.destination}</strong>
          <span className="mb-auto flex items-center gap-2 text-ui-caption text-muted-foreground"><CalendarDays size={16}/>{date(person.startDate)} – {date(person.endDate)}</span>
          <Button className="h-auto min-h-control-touch whitespace-normal" variant={relationship==='outgoing'?'outline':'secondary'} disabled={friendActionBusy===person.id}
            onClick={()=>void actOnFriend(user)}>{t(relationship==='accepted'?'chat.message':relationship==='incoming'?'common.accept':relationship==='outgoing'?'contacts.cancelInvitation':'contacts.addFriend')}</Button>
        </article>
      })}
    </div>
    {page.status==='loading'?<DiscoverLoading layout="people" count={page.items.length?1:3}/>
      :page.status==='error'?<div role="alert">{t('discover.placeFailure')} <Button variant="outline" onClick={page.load}>{t('common.retry')}</Button></div>
      :page.next?<Button variant="outline" onClick={page.load}>{t('feed.communityLoadMore')}</Button>
      :!page.items.length && <p role="status" className="rounded-ui-lg bg-secondary p-4 text-center">{t('discover.noCompanions')}</p>}
  </section>
}
