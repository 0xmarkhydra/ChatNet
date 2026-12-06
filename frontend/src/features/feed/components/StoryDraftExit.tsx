import { useState } from 'react'

export default function StoryDraftExit({ onSave, onDiscard, onCancel }: { onSave: () => Promise<void>; onDiscard: () => void; onCancel: () => void }) {
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState(false)
  return <div className="absolute inset-0 z-50 grid place-items-center bg-black/65 p-4" role="presentation">
    <section role="alertdialog" aria-modal="true" aria-label="Lưu bản nháp?" className="w-full max-w-sm rounded-xl bg-background p-5 text-center text-foreground shadow-xl">
      <h2 className="text-lg font-semibold">Lưu bản nháp?</h2>
      <p className="my-3 text-sm text-muted-foreground">Bạn có thể tiếp tục chỉnh sửa Story sau.</p>
      {error && <p role="alert" className="text-sm text-destructive">Không thể lưu bản nháp. Vui lòng thử lại.</p>}
      <div className="grid divide-y divide-border">
        <button type="button" disabled={saving} className="py-3 font-medium text-primary" onClick={async () => { setSaving(true); setError(false); try { await onSave() } catch { setError(true); setSaving(false) } }}>Lưu bản nháp</button>
        <button type="button" disabled={saving} className="py-3 font-medium text-destructive" onClick={onDiscard}>Bỏ bản nháp</button>
        <button type="button" disabled={saving} className="py-3" onClick={onCancel}>Tiếp tục chỉnh sửa</button>
      </div>
    </section>
  </div>
}