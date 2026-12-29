import { useId, useLayoutEffect, useRef, useState, type KeyboardEvent } from 'react'
import { ChevronUp, Ellipsis } from 'lucide-react'
import { useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'

export type ExploreTab = 'all' | 'places' | 'topics' | 'people' | 'travel' | 'companions' | 'posts' | 'communities' | 'recent' | 'saved' | 'interpretation'
const tabs: { id: ExploreTab; title: UiCopyKey }[] = [
  { id: 'all', title: 'common.all' },
  { id: 'places', title: 'discover.places' },
  { id: 'posts', title: 'discover.posts' },
  { id: 'communities', title: 'discover.communities' },
  { id: 'recent', title: 'discover.recent' },
  { id: 'saved', title: 'discover.savedPlaces.title' },
  { id: 'topics', title: 'discover.topics' },
  { id: 'travel', title: 'discover.hubNav' },
  { id: 'companions', title: 'discover.companions' },
  { id: 'people', title: 'discover.people' },
  { id: 'interpretation', title: 'calls.ambientTab' },
]

export function parseTab(value: string | null): ExploreTab {
  return value === 'interpretation' ? 'all' : tabs.find(tab => tab.id === value)?.id ?? 'all'
}

export default function DiscoverNavigation({tab,onSelect}:{tab:ExploreTab;onSelect:(value:ExploreTab)=>void}) {
  const t=useUiTranslation()
  const [expanded,setExpanded]=useState(false)
  const menu=useRef<HTMLDivElement>(null)
  const toggle=useRef<HTMLButtonElement>(null)
  const menuId=useId()
  useLayoutEffect(()=>{
    const row=menu.current
    const active=row?.querySelector<HTMLElement>('[aria-current="page"]')
    if(!row || !active || expanded)return
    const left=active.getBoundingClientRect().left-row.getBoundingClientRect().left
    if(left<0 || left+active.offsetWidth>row.clientWidth) row.scrollLeft+=left-(row.clientWidth-active.offsetWidth)/2
  },[tab,expanded])

  function navigate(event:KeyboardEvent<HTMLElement>){
    if(event.key==='Escape' && expanded){
      setExpanded(false)
      toggle.current?.focus()
      return
    }
    if(!menu.current || event.altKey || event.ctrlKey || event.metaKey)return
    const buttons=Array.from(menu.current.querySelectorAll('button'))
    const index=buttons.findIndex(button=>button===event.target)
    if(index<0)return
    const next=event.key==='ArrowRight'?index+1:event.key==='ArrowLeft'?index-1:
      event.key==='Home'?0:event.key==='End'?buttons.length-1:null
    if(next===null)return
    event.preventDefault()
    buttons[(next+buttons.length)%buttons.length].focus()
  }

  return <nav className="explore-tabs items-start" aria-label={t('common.ui.discoverCategories')} onKeyDown={navigate}>
    <div ref={menu} id={menuId} className={'flex min-w-0 flex-1 gap-1.5 p-0.5 '+(expanded?
      'max-h-[36dvh] flex-wrap overflow-y-auto':'snap-x overflow-x-auto overscroll-x-contain [scrollbar-width:none]')}>
      {tabs.map(item=><button key={item.id} data-tab={item.id} type="button" aria-current={tab===item.id?'page':undefined}
        className={(tab===item.id?'active ':'')+'snap-start whitespace-nowrap px-3! text-ui-label! transition-colors hover:border-primary! focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring motion-reduce:transition-none'}
        onClick={()=>{setExpanded(false);onSelect(item.id)}}>{t(item.title)}</button>)}
    </div>
    <Button ref={toggle} variant="outline" size="icon" className="mt-0.5 size-control-touch px-0! xl:hidden" aria-controls={menuId}
      aria-expanded={expanded} aria-label={t(expanded?'common.collapse':'discover.moreTools')} onClick={()=>setExpanded(!expanded)}>
      {expanded?<ChevronUp size={19}/>:<Ellipsis size={19}/>}
    </Button>
  </nav>
}
