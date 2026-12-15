import { useUiTranslation } from '@/shared/i18n/locale'
import { Globe2, LockKeyhole, UsersRound } from 'lucide-react'
import PostComposerPicker from './PostComposerPicker'

export type PostVisibility = 'public' | 'friends' | 'private'

type Props = {
  value: PostVisibility
  disabled?: boolean
  onChange: (value: PostVisibility) => void
}

const audienceChoices = [
  { value: 'public', label: 'common.public', description: 'feed.audiencePublicHint', Icon: Globe2 },
  { value: 'friends', label: 'contacts.friends', description: 'feed.audienceFriendsHint', Icon: UsersRound },
  { value: 'private', label: 'feed.audiencePrivate', description: 'feed.audiencePrivateHint', Icon: LockKeyhole },
] as const

export default function PostAudiencePicker({ value, disabled = false, onChange }: Props) {
  const t = useUiTranslation()
  return <PostComposerPicker<PostVisibility> value={value} disabled={disabled} onChange={onChange}
    label={t('feed.audience')} triggerClassName="smart-audience-trigger"
    heading={<div className="smart-audience-menu-heading mb-1 grid gap-1 border-b border-border px-3 py-2">
      <strong className="text-sm font-semibold">{t('feed.audienceHeading')}</strong>
      <small className="text-xs text-muted-foreground">{t('feed.audienceHint')}</small>
    </div>}
    options={audienceChoices.map(choice => ({ ...choice, label: t(choice.label), description: t(choice.description) }))} />
}
