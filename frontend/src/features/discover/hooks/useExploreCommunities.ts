import { useEffect, useRef, useState } from 'react'
import type { ApiRequest } from '@/shared/types/api'
import { useScopedState } from '@/shared/hooks/useScopedState'
import { useLatest } from '@/shared/hooks/useLatest'
import { useUiTranslation } from '@/shared/i18n/locale'
import { joinExploreCommunity, listExploreCommunities, type PublicCommunity } from '../api/explore'

type LoadState = { status: 'loading' | 'ready' | 'error'; items: PublicCommunity[]; topics:string[]; before:number; next:number; attempt:number }

export function useExploreCommunities(request: ApiRequest, sessionId: string, active: boolean, query='', topic='') {
  const t=useUiTranslation()
  const api=useLatest(request)
  const q=query.trim().slice(0,100)
  const [state,setState]=useScopedState<LoadState>(JSON.stringify([sessionId,q,topic]),{status:'loading',topics:[],items:[],before:0,next:0,attempt:0})
  const [joiningId,setJoiningId]=useState<number|null>(null)
  const [notice,setNotice]=useState<'joined'|'requested'|'joinFailed'|null>(null)
  const joiningRef=useRef(false)
  const joined=useRef(new Set<number>())
  const {before,attempt,status}=state
  useEffect(()=>{
    if (!active || status!=='loading') return
    const controller=new AbortController()
    const load=async()=>{
      try {
        const response=await listExploreCommunities(api.current,controller.signal,q,before,topic)
        if(!response.ok) throw Error('Community request failed')
        const body=await response.json()
        const data:unknown=Array.isArray(body)?body:body?.items
        const topics=Array.isArray(body?.topics)?body.topics.filter((label:unknown)=>typeof label==='string' && label.trim()):[]
        if(!Array.isArray(data)) throw Error('Invalid communities')
        const page=data.filter((item):item is PublicCommunity=>item && Number.isSafeInteger(item.id) && item.id>0 &&
          (!before || item.id<before) && typeof item.name==='string' && item.visibility==='public')
        if(controller.signal.aborted)return
        setState(old=>({...old,status:'ready',topics:before?old.topics:topics,next:data.length===30?page.at(-1)?.id??0:0,
          items:[...new Map([...old.items,...page].filter(item=>!joined.current.has(item.id)).map(item=>[item.id,item])).values()]}))
      }catch{
        if(!controller.signal.aborted)setState(old=>({...old,status:'error'}))
      }
    }
    const timer=q && !before && !attempt ? window.setTimeout(()=>void load(),250) : undefined
    if(timer===undefined)void load()
    return ()=>{controller.abort();window.clearTimeout(timer)}
  },[active,api,q,topic,before,attempt,status,setState])

  async function join(id:number) {
    if(joiningRef.current)return
    joiningRef.current=true
    setJoiningId(id);setNotice(null)
    try {
      const response=await joinExploreCommunity(request,id)
      const result=await response.json()
      if(!response.ok || !['member','pending','requested'].includes(result?.status)) throw Error('Join failed')
      joined.current.add(id)
      setNotice(result.status==='member'?'joined':'requested')
      setState(old=>({...old,items:old.items.filter(item=>item.id!==id)}))
    } catch {setNotice('joinFailed')}
    finally {joiningRef.current=false;setJoiningId(null)}
  }
  const retry=()=>setState(old=>({...old,status:'loading',attempt:old.attempt+1,before:old.status==='error'?old.before:old.next}))
  return {...state,joiningId,join,retry,error:status==='error'?t('discover.communityError'):'',
    joinMessage:notice?t(`discover.${notice}`):''}
}
