import { Monitor, Moon, Sun, type LucideIcon } from 'lucide-react'
import { type UiCopyKey, useUiTranslation } from '@/shared/i18n/locale'
import { type Appearance, useAppearance } from '@/shared/theme/appearance'

const OPTIONS: { value: Appearance; label: UiCopyKey; hint: UiCopyKey; icon: LucideIcon }[] = [
  { value: 'system', label: 'settings.themeSystem', hint: 'settings.themeSystemHint', icon: Monitor },
  { value: 'light', label: 'settings.themeLight', hint: 'settings.themeLightHint', icon: Sun },
  { value: 'dark', label: 'settings.themeDark', hint: 'settings.themeDarkHint', icon: Moon },
]

/** Light, dark or follow the device: saved on this device, applied at once. */
export function AppearancePicker() {
  const t = useUiTranslation()
  const [appearance, setAppearance] = useAppearance()
  return (
    <div className="appearance-picker grid gap-3">
      <p className="m-0 text-ui-caption leading-[1.6] text-muted-foreground">{t('settings.themeIntro')}</p>
      <div
        role="radiogroup"
        aria-label={t('settings.themeLabel')}
        className="grid grid-cols-3 gap-2.5 app-mobile:grid-cols-1"
      >
        {OPTIONS.map(({ value, label, hint, icon: Icon }) => {
          const selected = appearance === value
          return (
            <button
              key={value}
              type="button"
              role="radio"
              aria-checked={selected}
              data-appearance={value}
              onClick={() => setAppearance(value)}
              className={
                'appearance-option flex flex-col items-start gap-2 rounded-ui-lg border p-4 text-left ' +
                'transition-[border-color,background-color,box-shadow] duration-200 ' +
                (selected
                  ? 'border-primary bg-primary/10 shadow-ui-sm'
                  : 'border-border-subtle bg-card hover:border-primary/40')
              }
            >
              <span className={'appearance-option-swatch flex size-9 items-center justify-center rounded-full ' +
                (selected ? 'bg-primary text-white' : 'bg-surface-input text-muted-foreground')}>
                <Icon size={18} aria-hidden="true" />
              </span>
              <span className="text-ui-label font-bold text-foreground">{t(label)}</span>
              <span className="text-ui-caption leading-[1.5] text-muted-foreground">{t(hint)}</span>
            </button>
          )
        })}
      </div>
    </div>
  )
}
