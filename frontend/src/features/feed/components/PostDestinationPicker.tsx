import { Hash, UserRound } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import PostComposerPicker from './PostComposerPicker'

type Destination = 'personal' | 'topic'

type Props = {
  value: Destination
  disabled?: boolean
  onChange: (value: Destination) => void
}

export default function PostDestinationPicker({ value, disabled, onChange }: Props) {
  const t = useUiTranslation()
  return <PostComposerPicker<Destination> value={value} disabled={disabled} onChange={onChange}
    label={t('feed.postDestination')} triggerClassName="post-composer-destination"
    options={[
      { value: 'personal', label: t('feed.personalDestination'), Icon: UserRound },
      { value: 'topic', label: t('feed.topicDestination'), Icon: Hash },
    ]} />
}
