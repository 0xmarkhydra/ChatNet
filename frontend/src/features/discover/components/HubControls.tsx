import type { ReactNode } from 'react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'
export const hubField='min-h-control-touch w-full min-w-0 rounded-xl border border-border bg-card px-3 py-2 text-sm text-foreground'
export const hubPanel='grid min-w-0 gap-3 rounded-2xl border border-border bg-card p-4'
export function HubField({label,children}:{label:string;children:ReactNode}) {
  return <label className="grid min-w-0 gap-1 text-sm font-medium">{label}{children}</label>
}
export function HubStatus({status,count,retry,more}:{status:'loading'|'error'|'more'|'end';count:number;retry:()=>void;more:()=>void}) {
  const t=useUiTranslation()
  if(status==='loading')return <p role="status" className="text-sm text-muted-foreground">{t('common.loadingDots')}</p>
  if(status==='error')return <Button variant="outline" onClick={retry}>{t('discover.placeFailure')} · {t('common.retry')}</Button>
  if(status==='more')return <Button variant="outline" onClick={more}>{t('discover.hubMore')}</Button>
  return count===0?<p className="rounded-xl bg-secondary p-4 text-sm text-muted-foreground">{t('discover.hubEmpty')}</p>:null
}
export function HubError({failed}:{failed:boolean}) {
  const t=useUiTranslation()
  return failed?<p role="alert" className="text-sm text-destructive">{t('discover.placeFailure')}</p>:null
}
