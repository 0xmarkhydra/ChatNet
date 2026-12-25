import { useEffect, useRef, useState } from 'react'
import { useLatest } from '@/shared/hooks/useLatest'
import type { HubPage } from '../api/travelCommunity'

export function useHubRead<T>(load:(signal:AbortSignal)=>Promise<T>) {
  const latest=useLatest(load)
  const [revision,setRevision]=useState(0)
  const [result,setResult]=useState<{data:T|null;failed:boolean;revision:number}>({data:null,failed:false,revision:-1})
  useEffect(()=>{
    const abort=new AbortController()
    void latest.current(abort.signal).then(data=>{if(!abort.signal.aborted)setResult({data,failed:false,revision})})
      .catch(()=>{if(!abort.signal.aborted)setResult({data:null,failed:true,revision})})
    return ()=>abort.abort()
  },[latest,revision])
  return {data:result.revision===revision?result.data:null,failed:result.revision===revision&&result.failed,reload:()=>setRevision(n=>n+1)}
}

export function useHubPage<T>(load:(before:number,signal:AbortSignal)=>Promise<HubPage<T>>,id:(item:T)=>number) {
  const latest=useLatest(load), identity=useLatest(id)
  const [items,setItems]=useState<T[]>([])
  const [before,setBefore]=useState(0)
  const [revision,setRevision]=useState(0)
  const [status,setStatus]=useState<'loading'|'error'|'more'|'end'>('loading')
  useEffect(()=>{
    const abort=new AbortController()
    void latest.current(before,abort.signal).then(page=>{
      if(abort.signal.aborted)return
      const keyOf=identity.current
      setItems(old=>{
        const existing=before?old:[],seen=new Set(existing.map(keyOf))
        return [...existing,...page.items.filter(item=>!seen.has(keyOf(item))&&seen.add(keyOf(item)))]
      })
      setStatus(page.hasMore&&page.items.length?'more':'end')
    }).catch(()=>{if(!abort.signal.aborted)setStatus('error')})
    return ()=>abort.abort()
  },[latest,identity,before,revision])
  return {items,status,more:()=>{if(status==='more'&&items.length){setStatus('loading');setBefore(id(items[items.length-1]))}},
    retry:()=>{setStatus('loading');setRevision(n=>n+1)},
    reload:()=>{setItems([]);setBefore(0);setStatus('loading');setRevision(n=>n+1)}}
}

export function useHubAction() {
  const lock=useRef(false), mounted=useRef(false)
  useEffect(()=>{mounted.current=true;return ()=>{mounted.current=false}},[])
  const [busy,setBusy]=useState(false)
  const [failed,setFailed]=useState(false)
  async function run(action:()=>Promise<unknown>,done?:()=>void) {
    if(lock.current)return
    lock.current=true;setBusy(true);setFailed(false)
    try {await action();if(mounted.current)done?.()}catch{if(mounted.current)setFailed(true)}finally{lock.current=false;if(mounted.current)setBusy(false)}
  }
  return {busy,failed,run}
}