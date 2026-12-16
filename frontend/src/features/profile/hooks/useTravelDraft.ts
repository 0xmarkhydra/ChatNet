import { useState } from 'react'

// Private, account-scoped draft only. Never cache visitor or invited content here.
// The server remains authoritative; retry is explicit and preserves the same UUID.
export function useTravelDraft<T>(scope:string,enabled=true) {
  const key='sovo:travel:draft:v1:'+scope
  const [value,setValue]=useState<T|null>(()=> {
    if(!enabled)return null
    try { const raw=localStorage.getItem(key); return raw&&raw.length<=64000?JSON.parse(raw) as T:null } catch { return null }
  })
  const [error,setError]=useState(false)
  function update(next:T|null) {
    setValue(next)
    if(!enabled)return
    try {
      if(next===null)localStorage.removeItem(key)
      else localStorage.setItem(key,JSON.stringify(next, (name,v)=>name==='url'?undefined:v))
      setError(false)
    } catch {setError(true)}
  }
  return [value,update,error] as const
}
