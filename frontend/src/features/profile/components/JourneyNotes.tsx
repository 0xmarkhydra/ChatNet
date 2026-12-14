import { useState } from 'react'
import { NotebookPen, Trash2 } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogTitle, DialogContent } from '@/shared/ui/dialog'
import { useUiTranslation } from '@/shared/i18n/locale'
import { localValues } from './JourneyPlaces'

export default function JourneyNotes({
  username,
  compact = false,
  onShow,
}: {
  username: string
  compact?: boolean
  onShow?: () => void
}) {
  const t = useUiTranslation()
  const key = 'travel:notes:' + username
  const [entries, setEntries] = useState(() => localValues(key))
  const [index, setIndex] = useState<number | null>(null)
  const [draft, setDraft] = useState('')
  const [error, setError] = useState(false)
  const [remove, setRemove] = useState(false)
  function edit(i: number) {
    setDraft(entries[i] ?? '')
    setIndex(i)
    setRemove(false)
    setError(false)
  }
  function save() {
    if (index == null) return
    const next = [...entries]
    if (remove) next.splice(index, 1)
    else if (index < 0) next.unshift(draft.trim())
    else next[index] = draft.trim()
    try {
      localStorage.setItem(key, JSON.stringify(next))
      setEntries(next)
      setIndex(null)
    } catch {
      setError(true)
    }
  }
  return (
    <section className="grid min-w-0 content-start gap-3 rounded-ui-xl border border-solid border-border-subtle bg-card p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          {compact ? (
            <button
              type="button"
              onClick={onShow}
              className="cursor-pointer border-0 bg-transparent p-0 text-ui-section font-bold! text-foreground hover:text-primary"
            >
              {t('profile.travelJournal')}
            </button>
          ) : (
            <strong>{t('profile.travelNotes')}</strong>
          )}
          <div className="text-ui-caption text-muted-foreground">{t('profile.travelLocal')}</div>
        </div>
        {(!compact || entries.length > 0) && (
          <Button size="sm" variant={compact ? 'secondary' : 'default'} onClick={() => edit(-1)}>
            <NotebookPen />
            {t('profile.travelWrite')}
          </Button>
        )}
      </div>
      {compact && !entries.length && (
        <button
          type="button"
          onClick={() => edit(-1)}
          className="flex min-h-36 cursor-pointer flex-col items-center justify-center gap-3 rounded-ui-lg border border-dashed border-primary/30 bg-accent/50 text-ui-label text-primary hover:bg-accent"
        >
          <NotebookPen size={28} />
          {t('profile.travelWrite')}
        </button>
      )}
      {(compact ? entries.slice(0, 2) : entries).map((note, i) => (
        <button
          type="button"
          key={i}
          onClick={() => edit(i)}
          className="cursor-pointer rounded-ui-lg border-0 bg-warning/10 p-4 text-start text-ui-body whitespace-pre-wrap text-foreground hover:bg-warning/20"
        >
          <span className="line-clamp-3 wrap-anywhere">{note}</span>
        </button>
      ))}
      <Dialog
        open={index != null}
        onOpenChange={(v) => {
          if (!v) setIndex(null)
        }}
      >
        <DialogContent>
          <DialogTitle>{t(remove ? 'profile.travelRemoveAsk' : 'profile.travelWrite')}</DialogTitle>
          <textarea
            aria-label={t('profile.travelJournal')}
            readOnly={remove}
            className="min-h-48 w-full rounded-ui-lg border border-solid border-border-subtle bg-background p-3 text-foreground"
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
          />
          <span className="text-ui-caption text-muted-foreground">
            {t(error ? 'profile.travelSaveError' : 'profile.travelLocal')}
          </span>
          <div className="flex justify-end gap-2">
            {index != null && index >= 0 && !remove && (
              <Button variant="ghost" onClick={() => setRemove(true)}>
                <Trash2 />
                {t('profile.travelRemove')}
              </Button>
            )}
            <Button disabled={!remove && !draft.trim()} onClick={save}>
              {t(remove ? 'profile.travelRemove' : 'profile.travelSave')}
            </Button>
          </div>
        </DialogContent>
      </Dialog>
    </section>
  )
}
