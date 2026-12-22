import { cn } from '../lib/utils'

/** Shared title typography for the application and page toolbars. */
export default function HeaderHeading({ title, subtitle, className }: {
  title: string
  subtitle?: string
  className?: string
}) {
  return (
    <div className={cn('app-page-heading', className)}>
      <strong role="heading" aria-level={1}>{title}</strong>
      {subtitle && <small>{subtitle}</small>}
    </div>
  )
}
