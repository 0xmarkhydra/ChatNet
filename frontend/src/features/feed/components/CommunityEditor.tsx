import { useRef, useState, type FormEvent } from 'react'
import { useApi } from '@/shared/context/ApiContext'
import { useUiTranslation } from '@/shared/i18n/locale'
import { createGroupConversation, updateCommunity } from '../../chat'
import type { Board } from '../hooks/useCommunityPage'

type Props = { board?: Board; onClose: () => void; onSave: (id: number) => void }

export default function CommunityEditor({ board, onClose, onSave }: Props) {
  const t = useUiTranslation()
  const { apiFetch } = useApi()
  const locked = useRef(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState(false)
  const field = 'mt-1 w-full rounded-xl border border-border bg-card px-3 py-2 font-normal text-foreground focus:border-primary'
  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (locked.current) return
    const form = event.currentTarget
    const values = new FormData(form)
    const get = (key: string) => String(values.get(key) ?? '').trim()
    const name = get('name')
    if (!board && (!name || new TextEncoder().encode(name).length > 120)) {
      const input = form.elements.namedItem('name') as HTMLInputElement
      input.setCustomValidity(t(name ? 'common.ui.groupNameTooLong' : 'chat.groupName'))
      input.reportValidity()
      return
    }
    const data = { description: get('description'), rules: get('rules'), topic: get('topic'), visibility: get('visibility') }
    locked.current = true
    setBusy(true)
    setError(false)
    try {
      const response = board ? await updateCommunity(apiFetch, board.id, data)
        : await createGroupConversation(apiFetch, { ...data, name, usernames: [] })
      if (!response.ok) throw new Error()
      const result = await response.json()
      if (!Number.isSafeInteger(result.id) || result.id <= 0) throw new Error()
      if (form.isConnected) onSave(result.id)
    } catch {
      setError(true)
    } finally {
      locked.current = false
      setBusy(false)
    }
  }

  return <form onSubmit={save} className="border-y border-border-subtle bg-muted/30 p-4">
    <fieldset disabled={busy} className="grid min-w-0 gap-3 text-sm font-medium">
      <legend className="mb-3 text-base font-bold">{t(board ? 'common.editInfo' : 'chat.communityCreate')}</legend>
      {!board && <label>{t('chat.groupName')}<input required name="name" maxLength={120} onInput={e => e.currentTarget.setCustomValidity('')} className={field} /></label>}
      <label>{t('chat.communityAccess')}
        <select name="visibility" defaultValue={board?.visibility ?? 'private'} className={field}>
          <option value="private">{t('common.private')}</option>
          <option value="public">{t('common.public')}</option>
        </select>
      </label>
      <label>{t('chat.communityTopic')}<input name="topic" defaultValue={board?.topic} maxLength={100} placeholder={t('common.ui.communityTopicExample')} className={field} /></label>
      <label>{t('chat.communityDescription')}<textarea name="description" rows={2} maxLength={500} defaultValue={board?.description} className={field} /></label>
      <label>{t('chat.communityRules')}<textarea name="rules" rows={4} maxLength={5000} defaultValue={board?.rules} className={field} /></label>
      {error && <p role="alert" className="text-destructive">{t('notifications.system.actionFailed')}</p>}
      <div className="flex flex-wrap justify-end gap-2">
        <button type="button" className="min-h-10 px-4" onClick={onClose}>{t('common.cancel')}</button>
        <button className="min-h-10 rounded-full bg-primary px-5 font-semibold text-primary-foreground">{t(busy ? 'common.processing' : board ? 'common.saveChanges' : 'chat.communityCreate')}</button>
      </div>
    </fieldset>
  </form>
}
