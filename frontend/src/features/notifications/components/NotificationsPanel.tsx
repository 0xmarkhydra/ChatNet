import { useUiTranslation } from '@/shared/i18n/locale'
import { Bell, Check, MessageCircle, UserPlus, X } from 'lucide-react'
import type { FriendConnection } from '../../contacts'

type Props = {
  requests: FriendConnection[]
  unreadTotal: number
  pushEnabled: boolean
  onAccept: (request: FriendConnection) => void
  onOpenContacts: () => void
  onOpenChat: () => void
  onEnableNotifications: () => void
  onClose: () => void
}

export default function NotificationsPanel({
  requests,
  unreadTotal,
  pushEnabled,
  onAccept,
  onOpenContacts,
  onOpenChat,
  onEnableNotifications,
  onClose,
}: Props) {
  const trUi = useUiTranslation()

  return (
    <div className="app-notifications-overlay fixed inset-0 z-90 flex justify-end" role="dialog" aria-modal="true" aria-label={trUi("common.notifications")}>
      <button type="button" className="absolute inset-0 cursor-default border-0 bg-foreground/20" aria-label={trUi("common.closeNotice")} onClick={onClose} />
      <section className="relative box-border flex min-h-full w-[min(100%,430px)] flex-col overflow-y-auto bg-card px-6 pt-7.5 pb-5 shadow-ui-overlay app-mobile:w-full app-mobile:px-4.25 app-mobile:pt-5.5 app-mobile:pb-[max(20px,env(safe-area-inset-bottom))]">
        <header className="flex items-start justify-between gap-4.5 border-b border-border-subtle px-1 pb-5.5">
          <div>
            <span className="text-ui-micro font-extrabold tracking-[.13em] text-muted-foreground">{trUi('notifications.socialUpdates')}</span>
            <h2 className="mx-0 mt-1.75 mb-1.25 text-[1.625rem] leading-[1.1] text-foreground app-mobile:text-[1.4375rem]">{trUi("common.notifications")}</h2>
            <p className="m-0 text-ui-caption leading-normal text-muted-foreground/80">{trUi('notifications.latestUpdates')}</p>
          </div>
          <button type="button" className="grid size-9 shrink-0 place-items-center rounded-[0.6875rem] border border-solid border-border-subtle bg-card text-muted-foreground hover:bg-surface-page hover:text-primary" aria-label={trUi("common.closeNotice")} onClick={onClose}><X size={18} /></button>
        </header>

        {!pushEnabled && (
          <button type="button" className="mt-5 mb-1.5 flex items-center gap-3 rounded-[0.875rem] border border-solid border-border bg-secondary p-3.5 text-left text-primary" onClick={onEnableNotifications}>
            <Bell size={20} aria-hidden="true" />
            <span className="flex flex-1 flex-col gap-1"><strong className="text-ui-label">{trUi("common.enableNotice")}</strong><small className="text-[0.6875rem] leading-[1.35] text-muted-foreground">{trUi('notifications.pushHint')}</small></span>
            <span className="text-ui-caption font-extrabold">{trUi("common.on")}</span>
          </button>
        )}

        <div className="flex flex-col gap-2.5 py-4.5">
          {requests.filter(request => request.direction === 'incoming').map(request => (
            <article className="box-border flex w-full items-start gap-3 rounded-[0.875rem] border border-solid border-border-subtle bg-card p-3.5 text-left text-foreground" key={request.id}>
              <span className="grid size-9.5 shrink-0 place-items-center rounded-ui-md bg-secondary text-(--soco-violet)"><UserPlus size={18} /></span>
              <div className="min-w-0">
                <strong className="text-ui-label">{request.displayName || request.username}</strong>
                <p className="mt-1 mb-1.75 mx-0 text-ui-caption leading-[1.4] text-muted-foreground">{trUi('notifications.friendSubtitle')}</p>
                <button type="button" className="inline-flex items-center gap-1.25 rounded-ui-sm border-0 bg-primary px-2.5 py-1.5 text-primary-foreground" onClick={() => onAccept(request)}><Check size={14} /><span className="text-[0.6875rem] font-[750]">{trUi("common.accept")}</span></button>
              </div>
            </article>
          ))}
          {unreadTotal > 0 && (
            <button type="button" className="box-border flex w-full items-start gap-3 rounded-[0.875rem] border border-solid border-border-subtle bg-card p-3.5 text-left text-foreground hover:border-border hover:bg-surface-input" onClick={onOpenChat}>
              <span className="grid size-9.5 shrink-0 place-items-center rounded-ui-md bg-secondary text-primary"><MessageCircle size={18} /></span>
              <div className="min-w-0"><strong className="text-ui-label">{trUi('notifications.newMessages')}</strong><p className="mt-1 mb-1.75 mx-0 text-ui-caption leading-[1.4] text-muted-foreground">{trUi('notifications.unreadTotal', { count: unreadTotal > 99 ? '99+' : unreadTotal })}</p><small className="text-[0.6875rem] text-muted-foreground/80">{trUi('notifications.openInbox')}</small></div>
            </button>
          )}
          {requests.filter(request => request.direction === 'incoming').length === 0 && unreadTotal === 0 && pushEnabled && (
            <div className="flex flex-col items-center px-5 py-17 text-center text-muted-foreground">
              <span className="mb-3.5 grid size-14 place-items-center rounded-[1.125rem] bg-secondary text-primary/70"><Bell size={22} /></span>
              <strong className="text-ui-body text-foreground">{trUi('notifications.allSeen')}</strong>
              <p className="mx-0 mt-1.75 mb-0 max-w-60 text-ui-caption leading-[1.45]">{trUi('notifications.newActivityHint')}</p>
            </div>
          )}
        </div>

        <button type="button" className="mt-auto flex items-center justify-between border-0 border-t border-solid border-border-subtle bg-transparent px-0.5 pt-3.75 pb-0.75 text-primary" onClick={onOpenContacts}>
          <span className="text-ui-caption font-[750]">{trUi('notifications.contactsRequests')}</span> <span className="text-ui-caption font-[750]" aria-hidden="true">→</span>
        </button>
      </section>
    </div>
  )
}