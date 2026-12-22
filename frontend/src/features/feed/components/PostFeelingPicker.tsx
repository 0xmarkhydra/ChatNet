import { useUiTranslation } from '@/shared/i18n/locale'
import { Check, SmilePlus, X } from 'lucide-react'
import { useState } from 'react'
import { POST_FEELINGS } from '../utils/feelings'

export default function PostFeelingPicker({ feelingPickerOpen, feelingId, disabled, onClose, onSelect, onClear }: {
  feelingPickerOpen: boolean
  feelingId: string
  disabled: boolean
  onClose: () => void
  onSelect: (id: string) => void
  onClear: () => void
}) {
  const trUi = useUiTranslation()

  const selected = POST_FEELINGS.find(feeling => feeling.id === feelingId)
  const [selectionRun, setSelectionRun] = useState(0)
  return (
    <section className="smart-feeling-picker grid min-w-0 gap-2.5 rounded-xl border border-border-subtle bg-surface-page p-3 overlay-compact:p-2.5" aria-label={trUi("common.ui.yourFeeling")}>
      <header className="smart-feeling-heading flex items-center justify-between gap-2.25">
        <strong className="inline-flex items-center gap-2 text-[length:--spacing(3.25)] font-[680] text-foreground"><SmilePlus size={17} aria-hidden="true" />{trUi("common.ui.feelingPrompt")}</strong>
        <button type="button" className="inline-grid size-7 shrink-0 place-items-center rounded-lg border-0 bg-transparent p-0 text-muted-foreground hover:bg-secondary" disabled={disabled} aria-label={trUi("common.ui.closeFeeling")} onClick={onClose}><X size={17} aria-hidden="true" /></button>
      </header>
      {selected && <div className="smart-feeling-selected inline-flex max-w-full items-center gap-1.5 justify-self-start rounded-full bg-composer-location/15 py-0.75 pr-1.25 pl-2.75 text-xs font-[630] leading-[1.45] text-composer-location">
        <span><span key={`${selected.id}:${selectionRun}`} className="smart-feeling-emoji inline-block origin-[50%_75%] leading-none" data-feeling={selected.id} aria-hidden="true">{selected.emoji}</span> {trUi('feed.feelingSelected', { feeling: trUi(`feed.feeling.${selected.id}`) })}</span>
        <button type="button" className="inline-grid size-7 shrink-0 place-items-center rounded-lg border-0 bg-transparent p-0 text-muted-foreground hover:bg-secondary" disabled={disabled} aria-label={trUi("common.ui.removeFeeling")} onClick={onClear}><X size={15} aria-hidden="true" /></button>
      </div>}
      {feelingPickerOpen && <div className="smart-feeling-options grid grid-cols-3 gap-1.75 overlay-compact:grid-cols-2" role="group" aria-label={trUi("chat.chooseReaction")}>
        {POST_FEELINGS.map(feeling => (
          <button key={feeling.id} type="button" disabled={disabled} aria-pressed={feelingId === feeling.id}
            className="inline-flex min-h-10 min-w-0 items-center justify-start gap-1.75 rounded-[--spacing(2.5)] border border-border-subtle bg-card px-2.5 py-2 text-left text-foreground hover:border-composer-location/40 hover:bg-composer-location/10 hover:text-composer-location aria-pressed:border-composer-location/40 aria-pressed:bg-composer-location/10 aria-pressed:text-composer-location disabled:opacity-55 overlay-compact:min-h-10.5"
            onClick={() => { setSelectionRun(run => run + 1); onSelect(feeling.id) }}>
            <span className="smart-feeling-emoji inline-block origin-[50%_75%] text-[length:--spacing(4.75)] leading-none font-semibold" data-feeling={feeling.id} aria-hidden="true">{feeling.emoji}</span>
            <span className="text-[length:var(--text-xs)] font-semibold">{trUi(`feed.feeling.${feeling.id}`)}</span>
            {feelingId === feeling.id && <Check size={15} className="ml-auto shrink-0" aria-hidden="true" />}
          </button>
        ))}
      </div>}
    </section>
  )
}