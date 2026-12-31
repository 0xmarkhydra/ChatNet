import { Volume2 } from 'lucide-react'
import type { UIMessageKey } from '../../i18n'

type Props = {
  t: (key: UIMessageKey) => string
  enabled: boolean
  onToggle: () => void
  onPreview: () => Promise<void>
  compact?: boolean
}

/** Shared presentation for both profile settings surfaces; the caller owns sound state. */
export default function ProfileMessageSoundSettings({ t, enabled, onToggle, onPreview, compact = false }: Props) {
  const toggleLabel = compact ? t(enabled ? 'profile.soundOff' : 'profile.soundOn') : t('profile.messageSound')

  return <>
    <div className="settings-row message-sound-row">
      <div><strong>{t('profile.messageSound')}</strong><small>{t('profile.messageSoundHint')}</small></div>
      <button type="button" role="switch" aria-checked={enabled}
        aria-label={toggleLabel}
        className={'switch-button' + (enabled ? ' on' : '')}
        onClick={onToggle}><span /></button>
    </div>
    {enabled && (
      <div className="settings-row message-sound-preview-row">
        <div><strong>{t('profile.soundPreview')}</strong><small>{t('profile.soundPreviewHint')}</small></div>
        <button type="button" className="settings-action message-sound-preview-button"
          aria-label={compact ? t('profile.soundPreview') : undefined}
          onClick={() => void onPreview()}>
          <Volume2 size={17} aria-hidden="true" /> {t('profile.soundPreview')}
        </button>
      </div>
    )}
  </>
}
