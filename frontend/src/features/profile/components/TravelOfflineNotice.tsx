import { useUiTranslation } from '@/shared/i18n/locale'
import { Button } from '@/shared/ui/button'

export default function TravelOfflineNotice({ retry }: { retry: () => void }) {
  const t = useUiTranslation()
  return <div role="status" className="flex flex-wrap items-center justify-between gap-2 rounded-ui-md border border-border-subtle bg-card p-3 text-ui-label text-muted-foreground">
    <span>{t('profile.travelCached')}</span>
    <Button variant="outline" size="sm" onClick={retry}>{t('common.retry')}</Button>
  </div>
}
