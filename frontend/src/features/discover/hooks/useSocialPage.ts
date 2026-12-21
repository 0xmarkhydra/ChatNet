import { useEffect } from 'react'
import type { ApiRequest } from '@/shared/types/api'
import { useLatest } from '@/shared/hooks/useLatest'
import { useScopedState } from '@/shared/hooks/useScopedState'

type Page<T> = {items:T[]; next:number|null}
type State<T> = Page<T> & {before:number; attempt:number; status:'loading'|'error'|'ready'}

export function useSocialPage<T extends {id:number}>(request:ApiRequest, query:string,
  read:(api:ApiRequest,q:string,before:number,signal:AbortSignal)=>Promise<Page<T>>) {
  const api=useLatest(request)
  const q=query.trim()
  const [state,setState]=useScopedState<State<T>>(q,{items:[],next:null,before:0,attempt:0,status:'loading'})
  const {before,attempt}=state
  useEffect(()=>{
    const controller=new AbortController()
    const fetchPage=()=>void read(api.current,q,before,controller.signal).then(page=>{
      if(controller.signal.aborted)return
      setState(old=>({...old,status:'ready',next:page.next,
        items:[...new Map([...old.items,...page.items].map(item=>[item.id,item])).values()]}))
    }).catch(()=>{if(!controller.signal.aborted)setState(old=>({...old,status:'error'}))})
    const timer=q && !before && !attempt ? window.setTimeout(fetchPage,250) : undefined
    if(timer===undefined) fetchPage()
    return ()=>{controller.abort();window.clearTimeout(timer)}
  },[api,q,before,attempt,read,setState])
  const load=()=>setState(old=>({...old,status:'loading',attempt:old.attempt+1,before:old.status==='error'?old.before:old.next??0}))
  return {...state,load}
}
