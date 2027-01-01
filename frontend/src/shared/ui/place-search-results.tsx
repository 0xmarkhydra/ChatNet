import type { ReactNode } from 'react'
import { Check, MapPin } from 'lucide-react'
import { Button } from './button'
import { Skeleton } from './skeleton'

type PlaceOption = { key: string; name: string; description?: string; selected?: boolean }

/** Shared visual treatment for catalog and map geocoder comboboxes. */
export function PlaceSearchResults({ id, label, items, active, onSelect, loading, message, footer }: {
  id: string
  label: string
  items: PlaceOption[]
  active: number
  onSelect: (index: number) => void
  loading?: boolean
  message?: ReactNode
  footer?: ReactNode
}) {
  return <div data-slot="place-search-dropdown" className="absolute inset-x-0 top-full z-30 mt-1.5 overflow-hidden rounded-ui-md border border-border-subtle bg-popover p-1 text-popover-foreground shadow-lg">
    {loading ? <div role="status" aria-label={label} className="grid gap-2 p-2">
      {[0,1,2].map(i => <div key={i} className="flex items-center gap-3">
        <Skeleton className="size-8 shrink-0 rounded-full"/>
        <div className="grid flex-1 gap-1"><Skeleton className="h-3 w-2/5"/><Skeleton className="h-2.5 w-1/4"/></div>
      </div>)}
    </div> : message}
    <div id={id} role="listbox" aria-label={label} className="max-h-60 overflow-y-auto overscroll-contain">
      {items.map((item,i) => <Button key={item.key} type="button" variant="ghost" size="content" id={id+'-'+i}
        role="option" tabIndex={-1} aria-selected={!!item.selected} data-active={active===i}
        className="min-h-12 w-full min-w-0 cursor-pointer justify-start gap-3 rounded-ui-sm border-0 bg-transparent px-2.5 py-1.5 text-start font-normal shadow-none hover:bg-accent data-[active=true]:bg-accent"
        onMouseDown={event=>event.preventDefault()} onClick={()=>onSelect(i)}>
        <span className="grid size-8 shrink-0 place-items-center rounded-full bg-primary/10 text-primary"><MapPin size={16}/></span>
        <span className="grid min-w-0 flex-1 gap-0.5">
          <span className="truncate text-ui-label font-medium text-foreground">{item.name}</span>
          {item.description && item.description!==item.name && <span className="truncate text-ui-caption font-normal text-muted-foreground">{item.description}</span>}
        </span>
        {item.selected && <Check size={16} className="shrink-0 text-primary"/>}
      </Button>)}
    </div>
    {footer && <div className="mt-1 border-t border-border-subtle px-2.5 py-1.5 text-end text-ui-caption text-muted-foreground">{footer}</div>}
  </div>
}
