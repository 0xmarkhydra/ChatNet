import { useUiTranslation } from '@/shared/i18n/locale'
import { BriefcaseBusiness, GraduationCap, LockKeyhole, MapPin, PencilLine, Users, Plus } from 'lucide-react'

import { Button } from '@/shared/ui/button'
import { cn } from '@/shared/lib/utils'

type Props = {
  username: string
  bio?: string
  city?: string
  workplace?: string
  school?: string
  iconEdit?: boolean
  grouped?: boolean
  friendCount?: number
  hasPrivateEmail?: boolean
  onEdit?: () => void
}

export default function ProfileDetailsCard({
  username,
  bio,
  city,
  workplace,
  school,
  iconEdit,
  grouped,
  friendCount,
  hasPrivateEmail,
  onEdit,
}: Props) {
  const trUi = useUiTranslation()

  const details = [
    { label: trUi('profile.city'), value: city, Icon: MapPin },
    { label: trUi('profile.work'), value: workplace, Icon: BriefcaseBusiness },
    { label: trUi('profile.school'), value: school, Icon: GraduationCap },
  ]
  const filled = details.filter((row) => row.value?.trim())
  const missing = grouped && onEdit ? details.filter((row) => !row.value?.trim()) : []
  return (
    <section
      className={
        iconEdit
          ? 'profile-quick-details grid min-w-0 gap-3 bg-card px-ui-1 pb-ui-2 text-foreground'
          : 'profile-page-about box-border grid min-w-0 gap-3 rounded-xl border border-solid border-border-subtle bg-card p-4 text-foreground'
      }
    >
      <header className="flex min-w-0 items-center justify-between gap-2">
        <h2 className={cn('m-0 tracking-tight text-foreground', iconEdit ? 'text-ui-section font-semibold' : 'text-[length:var(--text-lg)] leading-[1.4] font-[780]')}>
          {trUi(iconEdit ? 'profile.quickView' : 'profile.personalInfo')}
        </h2>
        {onEdit && (
          <Button
            variant="ghost"
            size="icon"
            className="size-9 shrink-0 rounded-full! bg-accent text-primary"
            aria-label={trUi('common.editInfo')}
            title={trUi('common.editInfo')}
            onClick={onEdit}
          >
            <PencilLine size={17} />
          </Button>
        )}
      </header>
      {bio?.trim() && (
        <p className="m-0 whitespace-pre-line text-ui-body leading-relaxed wrap-anywhere">{bio}</p>
      )}
      <div className="flex min-w-0 flex-wrap items-center gap-x-4 gap-y-2 text-ui-label">
        <span className="min-w-0 font-semibold text-primary wrap-anywhere">@{username}</span>
        {friendCount !== undefined && (
          <span className="inline-flex items-center gap-1.5 text-muted-foreground">
            <Users size={16} aria-hidden="true" />
            {trUi(grouped ? 'profile.friendCount' : 'profile.hasFriends', { count: friendCount })}
          </span>
        )}
      </div>
      {filled.length > 0 && (
        <dl className="m-0 grid min-w-0 gap-3 border-t border-border-subtle pt-3">
          {filled.map(({ label, value, Icon }) => (
            <div key={label} className="grid min-w-0 grid-cols-[auto_1fr] items-center gap-x-3">
              <dt className="contents">
                <span className="row-span-2 grid size-9 place-items-center rounded-ui-md bg-muted text-muted-foreground">
                  <Icon size={18} aria-hidden="true" />
                </span>
                <span className="text-ui-caption text-muted-foreground">{label}</span>
              </dt>
              <dd className="m-0 min-w-0 text-ui-body font-medium wrap-anywhere">{value}</dd>
            </div>
          ))}
        </dl>
      )}
      {missing.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {missing.map(({ label }) => (
            <Button
              key={label}
              variant="outline"
              size="sm"
              onClick={onEdit}
              className="min-h-9 rounded-full! border-dashed px-2! text-ui-caption! text-muted-foreground hover:text-primary"
            >
              <Plus size={14} />
              {label}
            </Button>
          ))}
        </div>
      )}
      {hasPrivateEmail && (
        <div className="flex items-center gap-2 border-t border-border-subtle pt-3 text-ui-caption text-muted-foreground">
          <LockKeyhole size={14} className="shrink-0" aria-hidden="true" />
          {trUi('profile.privateEmail')}
        </div>
      )}
    </section>
  )
}
