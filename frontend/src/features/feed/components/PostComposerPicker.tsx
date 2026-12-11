import { useCallback, useState, type ReactNode } from 'react'
import { ChevronDown, type LucideIcon } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { DropdownMenu, DropdownMenuContent, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuTrigger } from '@/shared/ui/dropdown-menu'

type Option<T extends string> = {
  value: T
  label: string
  description?: string
  Icon: LucideIcon
}

type Props<T extends string> = {
  value: T
  disabled?: boolean
  label: string
  options: readonly Option<T>[]
  triggerClassName: string
  heading?: ReactNode
  onChange: (value: T) => void
}

export default function PostComposerPicker<T extends string>({ value, disabled, label, options, triggerClassName, heading, onChange }: Props<T>) {
  const [open, setOpen] = useState(false)
  // Disabling during submission closes the menu permanently, not just until re-enable.
  if (disabled && open) setOpen(false)
  const [container, setContainer] = useState<HTMLElement | null>(null)
  const bindContainer = useCallback((node: HTMLDivElement | null) => {
    setContainer(node?.closest('dialog') ?? node)
  }, [])
  const current = options.find(option => option.value === value) ?? options[0]

  return (
    <div ref={bindContainer} className="min-w-0 max-w-full">
      <DropdownMenu modal={false} open={!disabled && open} onOpenChange={next => setOpen(!disabled && next)}>
        <DropdownMenuTrigger asChild>
          <Button variant="secondary" size="sm" disabled={disabled} aria-label={label}
            className={triggerClassName + ' h-7 min-h-7 max-w-full gap-2 rounded-ui-sm px-2 py-0 text-xs font-medium leading-none focus-visible:ring-1 focus-visible:ring-offset-0'}>
            <current.Icon size={14} aria-hidden="true" />
            <span className="truncate">{current.label}</span>
            <ChevronDown size={13} aria-hidden="true" />
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent container={container} align="start" aria-label={label}
          className={`smart-composer-picker-menu min-w-(--radix-dropdown-menu-trigger-width) max-h-(--radix-dropdown-menu-content-available-height) overflow-y-auto rounded-ui-sm p-1 ${heading ? "w-64 max-w-[calc(100dvw-16px)]" : "w-max max-w-[calc(100dvw-16px)]"}`}>
          {heading}
          <DropdownMenuRadioGroup value={value} onValueChange={next => {
            const option = options.find(item => item.value === next)
            if (option) onChange(option.value)
          }}>
            {options.map(({ value: optionValue, label: optionLabel, description, Icon }) => (
              <DropdownMenuRadioItem key={optionValue} value={optionValue} aria-label={optionLabel} className="min-h-8 gap-2 rounded-ui-sm px-2 py-1 text-xs leading-snug">
                <span className="flex min-w-0 items-center gap-2">
                  <Icon size={14} className="shrink-0" aria-hidden="true" />
                  <span className="grid min-w-0 gap-1">
                    <span>{optionLabel}</span>
                    {description && <small className="text-xs font-normal leading-snug text-muted-foreground">{description}</small>}
                  </span>
                </span>
              </DropdownMenuRadioItem>
            ))}
          </DropdownMenuRadioGroup>
        </DropdownMenuContent>
      </DropdownMenu>
    </div>
  )
}