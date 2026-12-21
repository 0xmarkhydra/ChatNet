import { useRef } from 'react'
import { useUiTranslation, type UiCopyKey } from '@/shared/i18n/locale'
import { SearchField } from '@/shared/ui/search-field'

type Props={label:UiCopyKey; value:string; onChange:(value:string)=>void; limit?:number; placeholder?:UiCopyKey}

export default function DiscoverSearch({label,value,onChange,limit=100,placeholder}:Props) {
  const t=useUiTranslation()
  const field=useRef<HTMLInputElement>(null)
  return <SearchField ref={field} maxLength={limit} value={value}
    aria-label={t(label)} placeholder={t(placeholder ?? label)} clearLabel={t('common.clearSearch')}
    className="bg-card focus-within:ring-ring [&>input]:text-base [&>button]:size-11 [&>button]:-mr-3"
    onValueChange={next=>{
      onChange(next)
      if (!next) field.current?.focus({preventScroll:true})
    }}/>
}
