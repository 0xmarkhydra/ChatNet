import { useEffect, useRef, useState } from 'react'
import { UiLocaleContext, useUiTranslation } from '@/shared/i18n/locale'
import { APP_LOCALES, APP_LOCALE_LABELS, loadAppLocalePreference, normalizeAppLocale } from '@/shared/i18n/supportedLocales'
import { Button } from '@/shared/ui/button'
import { Input } from '@/shared/ui/input'
import { inviteTester } from '../api/testflight'

function InviteForm() {
  const t = useUiTranslation()
  const [status, setStatus] = useState<'idle' | 'sending' | Awaited<ReturnType<typeof inviteTester>>>('idle')
  const pending = status === 'sending'
  return (
    <form className="mt-5 grid gap-2 text-sm" onSubmit={async event => {
      event.preventDefault()
      if (pending || status === 'accepted') return
      const email = String(new FormData(event.currentTarget).get('email')).trim()
      setStatus('sending')
      try {
        setStatus(await inviteTester(email))
      } catch {
        setStatus('unavailable')
      }
    }}>
      <label htmlFor="beta-email" className="font-semibold">{t('common.install.email')}</label>
      <Input id="beta-email" name="email" type="email" autoComplete="email" required maxLength={254}
        className="h-12 text-base" disabled={pending} onChange={() => setStatus('idle')}
        aria-invalid={status === 'invalid'} aria-describedby="invite-result" />
      <Button type="submit" size="lg" variant="outline" className="whitespace-normal px-2"
        disabled={pending || status === 'accepted'}>
        {pending ? t('common.sending') : t('common.install.invite')}
      </Button>
      <span id="invite-result" role="status" className="leading-relaxed">
        {status !== 'idle' && status !== 'sending' && t(`common.install.${status}`)}
      </span>
    </form>
  )
}

export default function InstallPage() {
  const [locale, setLocale] = useState(loadAppLocalePreference)
  return <UiLocaleContext.Provider value={{ locale }}>
    <Guide locale={locale} change={value => setLocale(normalizeAppLocale(value))} />
  </UiLocaleContext.Provider>
}

function Guide({ locale, change }: { locale: string; change: (value: string) => void }) {
  const t = useUiTranslation()
  const [android, setAndroid] = useState(() => /android/i.test(navigator.userAgent))
  const qr = useRef<HTMLCanvasElement>(null)
  useEffect(() => {
    const canvas = qr.current
    if (!canvas) return
    void import('qrcode').then(({ default: code }) =>
      code.toCanvas(canvas, new URL('/cai-app', location.origin).href, { width: 216, margin: 4 })
    ).catch(() => { canvas.hidden = true })
  }, [])

  const steps = [
    [t('common.install.first'), t('common.install.get'), 'https://apps.apple.com/app/testflight/id899247664'],
    [t('common.install.second'), t('common.install.join'), 'https://testflight.apple.com/join/2uXGBB7n'],
  ]
  return (
    <main lang={locale} className="fixed inset-0 overflow-y-auto bg-background text-foreground">
      <title>{t('common.install.title')}</title>
      <div className="mx-auto flex min-h-full max-w-4xl items-center justify-center px-4 py-8">
        <section className="grid w-full max-w-md overflow-hidden rounded-3xl bg-card shadow-xl lg:max-w-4xl lg:grid-cols-5">
          <aside className="hidden flex-col items-center justify-center gap-5 bg-linear-to-br from-indigo-700 to-violet-700 p-10 text-center text-white lg:col-span-2 lg:flex">
            <canvas ref={qr} className="rounded-2xl" aria-label={t('common.install.scan')} />
            <p className="m-0 text-base leading-relaxed">{t('common.install.scan')}</p>
          </aside>
          <div className="p-5 sm:p-9 lg:col-span-3">
            <div className="flex items-center justify-between gap-2">
              <img src="/soco-mark.svg" alt="" width="48" height="48" />
              <select aria-label={t('common.language')} value={locale} onChange={e => change(e.target.value)}
                className="min-h-11 rounded-xl border-0 bg-muted px-3 text-base text-foreground">
                {APP_LOCALES.map(key => <option key={key} value={key}>{APP_LOCALE_LABELS[key]}</option>)}
              </select>
            </div>
            <h1 className="my-5 text-2xl font-bold tracking-tight">{t('common.install.title')}</h1>
            <div className="mb-6 flex gap-1 rounded-2xl bg-muted p-1">
              {['iPhone', 'Android'].map(device => {
                const selected = android === (device === 'Android')
                return <Button key={device} size="lg" variant={selected ? 'default' : 'ghost'} className="flex-1 px-2"
                  aria-pressed={selected} onClick={() => setAndroid(device === 'Android')}>{device}</Button>
              })}
            </div>
            <Button asChild size="lg" className="min-h-12 w-full no-underline">
              <a href="/">{t('common.install.web')}</a>
            </Button>
            <p className="my-4 text-base leading-relaxed">
              {android ? t('common.install.chrome') : t('notifications.system.installIos')}
            </p>
            {!android && <details>
              <summary className="cursor-pointer py-3 font-semibold text-primary">{t('common.install.beta')}</summary>
              <ol className="m-0 grid list-none gap-6 p-0">
                {steps.map(([hint, label, href], i) => (
                  <li key={href} className="flex gap-3">
                    <span className="grid size-7 shrink-0 place-items-center rounded-full bg-muted font-bold text-primary">{i + 1}</span>
                    <div className="min-w-0 flex-1">
                      <p className="mt-0 mb-3 text-base leading-relaxed">{hint}</p>
                      <Button asChild size="lg" variant={i === steps.length - 1 ? 'default' : 'outline'}
                        className="min-h-12 h-auto w-full whitespace-normal px-2 py-2 text-center no-underline">
                        <a href={href}>{label}</a>
                      </Button>
                    </div>
                  </li>
                ))}
              </ol>
              <InviteForm />
              <details className="text-sm leading-relaxed">
                <summary className="cursor-pointer py-3 font-semibold text-primary">{t('common.install.code')}</summary>
                {t('common.install.help')}
              </details>
            </details>}
          </div>
        </section>
      </div>
    </main>
  )
}
