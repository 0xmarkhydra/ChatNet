import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useRef, type ReactNode } from 'react'
import { X } from 'lucide-react'

type Props = {
  title: string
  compactComposer?: boolean
  fullScreenBrand?: boolean
  busy?: boolean
  closeLabel?: string
  onClose: () => void
  children: ReactNode
}

export default function ProfileOverlay({ title, compactComposer = false, fullScreenBrand = false, busy = false, closeLabel, onClose, children }: Props) {
  const trUi = useUiTranslation()

  const dialog = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const previous = document.activeElement instanceof HTMLElement ? document.activeElement : null
    const element = dialog.current
    element?.showModal()
    element?.querySelector<HTMLElement>('[data-slot="composer-close"], .profile-overlay-body textarea, .profile-overlay-body input:not([type="file"]), .profile-overlay-body button:not([disabled])')?.focus({ preventScroll: true })
    return () => {
      element?.close()
      previous?.focus({ preventScroll: true })
    }
  }, [])

  return (
    <dialog ref={dialog} data-slot={fullScreenBrand ? 'newsfeed-fullscreen-composer' : compactComposer ? 'post-composer-dialog' : undefined}
      className={fullScreenBrand ? 'profile-post-dialog fixed inset-0 m-0 h-dvh max-h-dvh w-full max-w-none flex-col overflow-hidden rounded-none border-0 bg-card p-0 text-foreground open:flex backdrop:bg-card' : compactComposer ? 'fixed inset-0 m-auto max-h-[calc(100dvh-24px)] w-[calc(100dvw-24px)] max-w-140 flex-col overflow-hidden rounded-ui-lg border border-border bg-card p-0 text-foreground shadow-lg open:flex backdrop:bg-black/35' : 'profile-overlay profile-post-dialog box-border max-h-[calc(100dvh-40px)] w-[min(660px,calc(100dvw-28px))] flex-col overflow-hidden rounded-ui-lg border border-border bg-card p-0 text-foreground shadow-[0_24px_76px_rgba(18,34,65,0.2)] open:flex backdrop:bg-background/80 overlay-compact:max-h-[calc(100dvh-16px)] overlay-compact:w-[calc(100vw-16px)] overlay-compact:max-w-[calc(100vw-16px)]'}
      aria-label={title} aria-modal="true"
      onCancel={event => {
        // The native file picker dispatches a bubbling `cancel` event on its input
        // when the user selects Cancel. Only the dialog’s own Escape should close it.
        if (event.target !== event.currentTarget) return
        event.preventDefault()
        if (!busy) onClose()
      }}
      onClick={event => {
        if (event.target !== event.currentTarget || busy) return
        const bounds = event.currentTarget.getBoundingClientRect()
        if (event.clientX < bounds.left || event.clientX > bounds.right || event.clientY < bounds.top || event.clientY > bounds.bottom) onClose()
      }}>
      {fullScreenBrand ? <header className="grid shrink-0 grid-cols-[44px_minmax(0,1fr)_44px] items-center gap-2 border-b border-border-subtle px-4 pb-3 pt-[max(12px,env(safe-area-inset-top))]">
        <span aria-hidden="true" />
        <h2 className="m-0 flex items-center justify-center gap-2 text-lg font-bold tracking-tight text-foreground">
          <img src="/soco-mark.svg" width={32} height={32} alt="" className="size-8 shrink-0" />
          SOVO
        </h2>
        <button data-slot="composer-close" type="button" disabled={busy} onClick={onClose} aria-label={closeLabel ?? trUi("common.ui.closePostComposer")} className="grid size-11 place-items-center rounded-full border-0 bg-secondary text-foreground disabled:opacity-40"><X size={22} aria-hidden="true" /></button>
      </header> : compactComposer ? <header className="grid h-14 shrink-0 grid-cols-[40px_minmax(0,1fr)_40px] items-center gap-2 border-b border-border px-3">
        <span aria-hidden="true" />
        <h2 className="m-0 text-center text-ui-section font-semibold text-foreground">{title}</h2>
        <button data-slot="composer-close" type="button" disabled={busy} onClick={onClose} aria-label={closeLabel ?? trUi("common.ui.closePostComposer")} className="grid size-10 place-items-center rounded-full border-0 bg-transparent text-muted-foreground hover:bg-secondary focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-40"><X size={20} aria-hidden="true" /></button>
      </header> : <header className="profile-overlay-heading relative flex min-h-15.5 shrink-0 items-center justify-center border-0 border-b border-solid border-border px-15.5 py-3 overlay-compact:min-h-14.75 overlay-compact:px-13 overlay-compact:py-2.5">
        <h2 className="m-0 text-center text-[1.1875rem] font-bold tracking-[-0.015625rem] text-(--soco-navy) overlay-compact:text-ui-section">{title}</h2>
        <button type="button" className="absolute top-3.25 right-3.5 grid size-9 cursor-pointer place-items-center rounded-full border-0 bg-background p-0 text-muted-foreground overlay-compact:top-2.75 overlay-compact:right-2.75" disabled={busy} onClick={onClose} aria-label={closeLabel ?? trUi("common.ui.closePostComposer")}><X size={20} aria-hidden="true" /></button>
      </header>}
      <div className={fullScreenBrand ? 'profile-overlay-body flex min-h-0 flex-1 flex-col overflow-y-auto overscroll-contain pb-[max(12px,env(safe-area-inset-bottom))] overlay-compact:min-w-0 overlay-compact:overflow-x-hidden' : compactComposer ? 'flex min-h-0 flex-col overflow-y-auto' : 'profile-overlay-body min-h-0 overflow-y-auto overscroll-contain overlay-compact:min-w-0 overlay-compact:overflow-x-hidden'}>{children}</div>
    </dialog>
  )
}