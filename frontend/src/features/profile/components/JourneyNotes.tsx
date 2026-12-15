import { useState } from 'react'
import { NotebookPen, Trash2 } from 'lucide-react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogTitle, DialogContent } from '@/shared/ui/dialog'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'
import { validNoteText } from '../api/travelPrivate'

export default function JourneyNotes({
  privateData,
  compact = false,
  onShow,
}: {
  privateData: TravelPrivateState
  compact?: boolean
  onShow?: () => void
}) {
  const t = useUiTranslation()
  const entries = privateData.notes
  const [editing, setEditing] = useState<{ id: string; existing: boolean; version: string } | null>(null)
  const [draft, setDraft] = useState('')
  const [remove, setRemove] = useState(false)
  function edit(i: number) {
    const note = entries[i]
    setDraft(note?.content ?? '')
    setEditing({ id: note?.id ?? crypto.randomUUID(), existing: !!note, version: note?.updatedAt ?? 'new' })
    setRemove(false)
  }
  async function save() {
    if (!editing) return
    const saved = await privateData.mutate(remove ? { kind: 'delete', id: editing.id, version: editing.version } : { kind: 'note', id: editing.id, content: draft.trim(), version: editing.version })
    if (saved) setEditing(null)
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
          <div className="text-ui-caption text-muted-foreground">{t('profile.passportPrivate')}</div>
        </div>
        {(!compact || entries.length > 0) && (
          <Button size="sm" variant={compact ? 'secondary' : 'default'} disabled={!privateData.writable} onClick={() => edit(-1)}>
            <NotebookPen />
            {t('profile.travelWrite')}
          </Button>
        )}
      </div>
      {compact && !privateData.loading && !privateData.error && !entries.length && (
        <button
          type="button"
          disabled={!privateData.writable} onClick={() => edit(-1)}
          className="flex min-h-36 cursor-pointer flex-col items-center justify-center gap-3 rounded-ui-lg border border-dashed border-primary/30 bg-accent/50 text-ui-label text-primary hover:bg-accent"
        >
          <NotebookPen size={28} />
          {t('profile.travelWrite')}
        </button>
      )}
      {(compact ? entries.slice(0, 2) : entries).map((note, i) => (
        <button
          type="button"
          key={note.id}
          disabled={!privateData.writable}
          onClick={() => edit(i)}
          className="cursor-pointer rounded-ui-lg border-0 bg-warning/10 p-4 text-start text-ui-body whitespace-pre-wrap text-foreground hover:bg-warning/20"
        >
          <span className="line-clamp-3 wrap-anywhere">{note.content}</span>
        </button>
      ))}
      {privateData.loading && <p role="status">{t('common.loading')}</p>}
      {!compact && privateData.cursor && <Button variant="outline" disabled={privateData.loading || privateData.busy || !!privateData.pending} onClick={() => void privateData.more()}>{t('profile.loadOlderPosts')}</Button>}
      <Dialog
        open={editing != null}
        onOpenChange={(v) => {
          if (!v && !privateData.busy) setEditing(null)
        }}
      >
        <DialogContent>
          <DialogTitle>{t(remove ? 'profile.travelRemoveAsk' : 'profile.travelWrite')}</DialogTitle>
          <textarea
            aria-label={t('profile.travelJournal')}
            readOnly={remove || privateData.busy || !!privateData.pending}
            className="min-h-48 w-full rounded-ui-lg border border-solid border-border-subtle bg-background p-3 text-foreground"
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
          />
          <span className="text-ui-caption text-muted-foreground">
            {t(privateData.conflict ? 'profile.travelNoteConflict' : privateData.error ? 'profile.travelSaveError' : privateData.busy ? 'common.saving' : 'profile.passportPrivate')}
          </span>
          <div className="flex justify-end gap-2">
            {editing?.existing && !remove && (
              <Button variant="ghost" disabled={!privateData.writable} onClick={() => setRemove(true)}>
                <Trash2 />
                {t('profile.travelRemove')}
              </Button>
            )}
            <Button disabled={!privateData.writable || (!remove && !validNoteText(draft))} onClick={() => void save()}>
              {t(remove ? 'profile.travelRemove' : 'profile.travelSave')}
            </Button>
          </div>
        </DialogContent>
      </Dialog>
    </section>
  )
}