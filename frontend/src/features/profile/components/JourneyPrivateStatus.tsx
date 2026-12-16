import { useState } from 'react'
import { Button } from '@/shared/ui/button'
import { useUiTranslation } from '@/shared/i18n/locale'
import type { TravelPrivateState } from '../hooks/useTravelPrivate'

export default function JourneyPrivateStatus({ data }: { data: TravelPrivateState }) {
  const t = useUiTranslation()
  const [confirmDiscard, setConfirmDiscard] = useState(false)
  const [confirmImport, setConfirmImport] = useState(false)
  if (!data.legacy && !data.pending && !data.error && !data.busy && !data.storageUnavailable) return null
  return <section className="grid min-w-0 gap-2 rounded-ui-lg border border-border-subtle bg-card p-3 text-ui-caption">
    {data.storageUnavailable && <p role="alert">{t('profile.travelRecoveryUnavailable')}</p>}
    {data.error && <p role="alert">{t(data.conflict ? 'profile.travelNoteConflict' : 'profile.travelSaveError')}</p>}
    {data.busy && <p role="status">{t('common.saving')}</p>}
    {data.pending ? <>
      <p>{t(data.pending.kind === 'import' ? 'profile.travelImportPending' : 'profile.travelRecoveryHint')}</p>
      <div className="flex flex-wrap gap-2">
        <Button size="sm" variant="outline" disabled={data.busy || data.loading} onClick={() => void data.verify()}>{t(data.pending.kind === 'import' ? 'common.retry' : 'profile.travelRecoveryVerify')}</Button>
        {data.pending.kind !== 'import' && <Button size="sm" variant="ghost" disabled={data.busy || data.loading} onClick={() => setConfirmDiscard(true)}>{t('profile.travelRecoveryDiscard')}</Button>}
      </div>
      {confirmDiscard && data.pending.kind !== 'import' && <div className="grid gap-2">
        <p>{t('profile.travelPrivateDiscardHint')}</p>
        <div className="flex gap-2"><Button size="sm" variant="outline" onClick={() => setConfirmDiscard(false)}>{t('common.cancel')}</Button><Button size="sm" disabled={data.busy} onClick={() => { setConfirmDiscard(false); void data.discard() }}>{t('common.confirm')}</Button></div>
      </div>}
    </> : <>
      {data.error && <Button size="sm" variant="outline" disabled={data.busy || data.loading} onClick={data.retry}>{t('common.retry')}</Button>}
      {data.legacy && <>
        <p>{t('profile.travelImportHint')}</p>
        {!confirmImport ? <Button size="sm" variant="outline" disabled={!data.writable} onClick={() => setConfirmImport(true)}>{t('profile.travelImportLocal')}</Button> :
          <div className="flex flex-wrap gap-2"><Button size="sm" variant="outline" onClick={() => setConfirmImport(false)}>{t('common.cancel')}</Button><Button size="sm" disabled={!data.writable} onClick={() => { setConfirmImport(false); void data.importLocal() }}>{t('common.confirm')}</Button></div>}
      </>}
    </>}
  </section>
}
