import { useUiTranslation } from '@/shared/i18n/locale'
import { useState } from 'react'

export default function StoryDraftExit({ onSave, onDiscard, onCancel }: { onSave: () => Promise<void>; onDiscard: () => void; onCancel: () => void }) {
  const trUi = useUiTranslation()
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState(false)
  return <div className="absolute inset-0 z-50 grid place-items-center bg-black/65 p-4" role="presentation">
    <section role="alertdialog" aria-modal="true" aria-label={trUi('feed.storyEditor.saveDraftTitle')} className="w-full max-w-sm rounded-xl bg-background p-5 text-center text-foreground shadow-xl">
      <h2 className="text-lg font-semibold">{trUi('feed.storyEditor.saveDraftTitle')}</h2>
      <p className="my-3 text-sm text-muted-foreground">{trUi('feed.storyEditor.saveDraftHint')}</p>
      {error && <p role="alert" className="text-sm text-destructive">{trUi('feed.storyEditor.saveDraftError')}</p>}
      <div className="grid divide-y divide-border">
        <button type="button" disabled={saving} className="py-3 font-medium text-primary" onClick={async () => { setSaving(true); setError(false); try { await onSave() } catch { setError(true); setSaving(false) } }}>{trUi('feed.storyEditor.saveDraft')}</button>
        <button type="button" disabled={saving} className="py-3 font-medium text-destructive" onClick={async () => { setSaving(true); try { await onDiscard() } catch { setError(true); setSaving(false) } }}>{trUi('feed.storyEditor.discardDraft')}</button>
        <button type="button" disabled={saving} className="py-3" onClick={onCancel}>{trUi('feed.storyEditor.continueEditing')}</button>
      </div>
    </section>
  </div>
}