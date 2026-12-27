import { useEffect, useRef, useState } from 'react'
import { UiLocaleContext, useUiTranslation } from '@/shared/i18n/locale'
import { APP_LOCALES, APP_LOCALE_LABELS, loadAppLocalePreference, normalizeAppLocale } from '@/shared/i18n/supportedLocales'
import { Button } from '@/shared/ui/button'
import { Input } from '@/shared/ui/input'
import { inviteTester } from '../api/testflight'

const TESTFLIGHT_APP = 'https://apps.apple.com/app/testflight/id899247664'
const TESTFLIGHT_INVITE = 'https://testflight.apple.com/join/2uXGBB7n'
const GOOGLE_PLAY = 'https://play.google.com/store/apps/details?id=cloud.codelocal.soco'
type Device = 'choose' | 'ios' | 'android'

function detectDevice(): Device {
  const ua = navigator.userAgent
  const ios = /iPhone|iPad|iPod/i.test(ua) || (/Macintosh/i.test(ua) && navigator.maxTouchPoints > 1)
  return ios ? 'ios' : /Android/i.test(ua) ? 'android' : 'choose'
}

function embeddedBrowser(): 'ios' | 'android' | null {
  const ua = navigator.userAgent
  if (/Zalo|FBAN|FBAV|Instagram/i.test(ua)) return /Android/i.test(ua) ? 'android' : 'ios'
  if (/; wv\)/i.test(ua)) return 'android'
  return null
}

function InviteForm() {
  const t = useUiTranslation()
  const [status, setStatus] = useState<'idle' | 'sending' | Awaited<ReturnType<typeof inviteTester>>>('idle')
  const [consent, setConsent] = useState(false)
  const pending = status === 'sending'
  return (
    <form className="mt-5 grid gap-2 text-sm" onSubmit={async event => {
      event.preventDefault()
      if (pending || status === 'accepted' || !consent) return
      const email = String(new FormData(event.currentTarget).get('email')).trim()
      setStatus('sending')
      try { setStatus(await inviteTester(email)) } catch { setStatus('unavailable') }
    }}>
      <label htmlFor="beta-email" className="font-semibold">{t('common.install.email')}</label>
      <Input id="beta-email" name="email" type="email" autoComplete="email" required maxLength={254}
        className="h-12 text-base" disabled={pending} onChange={() => { setStatus('idle'); setConsent(false) }}
        aria-invalid={status === 'invalid'} aria-describedby="invite-result" />
      <label className="flex min-h-12 items-center gap-2 leading-relaxed">
        <input type="checkbox" required checked={consent} onChange={event => setConsent(event.target.checked)} disabled={pending} />
        <span>{t('common.install.consent')}</span>
      </label>
      <Button type="submit" size="lg" variant="outline" className="h-auto min-h-12 whitespace-normal px-2"
        disabled={pending || status === 'accepted' || !consent}>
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
  const [device, setDevice] = useState<Device>(() => detectDevice())
  const [iosStep, setIosStep] = useState<1 | 2>(1)
  const heading = useRef<HTMLHeadingElement>(null)
  const qr = useRef<HTMLCanvasElement>(null)
  const embedded = embeddedBrowser()

  useEffect(() => {
    const canvas = qr.current
    if (!canvas) return
    void import('qrcode').then(({ default: code }) => code.toCanvas(canvas, new URL('/cai-app', location.origin).href, { width: 216, margin: 4 }))
      .catch(() => { canvas.hidden = true })
  }, [device])
  useEffect(() => { heading.current?.focus({ preventScroll: true }) }, [device, iosStep])

  const changeDevice = (next: Device) => { setDevice(next); setIosStep(1) }
  const embeddedCopy = embedded ? (embedded === 'ios' ? t('common.install.embeddedIos') : t('common.install.embeddedAndroid')) : ''
  const iosStepTitle = iosStep === 1 ? t('common.install.stepOne') : t('common.install.stepTwo')
  return (
    <main lang={locale} className="fixed inset-0 overflow-y-auto bg-background text-foreground">
      <title>{t('common.install.title')}</title>
      <div className="mx-auto flex min-h-full max-w-4xl items-center justify-center px-4 py-8">
        <section className="group grid w-full max-w-md overflow-hidden rounded-3xl bg-card shadow-xl lg:has-[aside]:max-w-4xl lg:has-[aside]:grid-cols-5">
          {device === 'choose' && !embedded && <aside className="flex flex-col items-center justify-center gap-5 bg-linear-to-br from-indigo-700 to-violet-700 p-8 text-center text-white lg:col-span-2 lg:p-10">
            <canvas ref={qr} width="216" height="216" className="max-w-full rounded-2xl" aria-label={t('common.install.scan')} />
            <p className="m-0 text-base leading-relaxed">{t('common.install.scan')}</p>
          </aside>}
          <div className="min-w-0 p-5 sm:p-9 lg:group-has-[aside]:col-span-3">
            <div className="flex items-center justify-between gap-2">
              <img src="/soco-mark.svg" alt="" width="48" height="48" />
              <select aria-label={t('common.language')} value={locale} onChange={e => change(e.target.value)} className="min-h-12 rounded-xl border-0 bg-muted px-3 text-base text-foreground">
                {APP_LOCALES.map(key => <option key={key} value={key}>{APP_LOCALE_LABELS[key]}</option>)}
              </select>
            </div>
            <h1 className="my-5 text-2xl font-bold tracking-tight">{t('common.install.title')}</h1>
            <Button asChild size="lg" className="h-auto min-h-12 w-full whitespace-normal px-2 text-center no-underline"><a href="/">{t('common.install.web')}</a></Button>
            {embedded ? <p role="alert" className="mt-4 rounded-xl bg-muted p-3 leading-relaxed">{embeddedCopy}</p> :
              <section id={device} className="mt-6 grid gap-3">
                <h2 ref={heading} tabIndex={-1} className="m-0 text-xl font-semibold">
                  {device === 'choose' ? t('common.install.choose') : device === 'android' ? t('common.install.androidTitle') : iosStepTitle}
                </h2>
                {device === 'choose' && <>
                  <Button variant="outline" className="min-h-12" onClick={() => changeDevice('ios')}>iPhone / iPad</Button>
                  <Button variant="outline" className="min-h-12" onClick={() => changeDevice('android')}>Android</Button>
                </>}
                {device === 'android' && <>
                  <p className="m-0 leading-relaxed">{t('common.install.chrome')}</p>
                </>}
                {device === 'ios' && <>
                  <p className="m-0 leading-relaxed">{iosStep === 1 ? t('common.install.first') : t('common.install.second')}</p>
                  <Button asChild variant="outline" className="h-auto min-h-12 whitespace-normal py-2 text-center">
                    <a href={iosStep === 1 ? TESTFLIGHT_APP : TESTFLIGHT_INVITE}>
                      {iosStep === 1 ? t('common.install.get') : t('common.install.join')}
                    </a>
                  </Button>
                  <Button variant="ghost" className="h-auto min-h-12 whitespace-normal px-1 py-2"
                    onClick={() => setIosStep(iosStep === 1 ? 2 : 1)}>
                    {iosStep === 1 ? t('common.install.skip') : t('common.back')}
                  </Button>
                  {iosStep === 2 && <details className="text-sm leading-relaxed">
                    <summary className="min-h-12 cursor-pointer py-3 font-semibold">{t('common.install.code')}</summary>
                    {t('common.install.help')}
                  </details>}
                  <details>
                    <summary className="min-h-12 cursor-pointer py-3 font-semibold">{t('common.install.invite')}</summary>
                    <InviteForm />
                  </details>
                </>}
                {device !== 'choose' && <Button variant="ghost" className="min-h-12" onClick={() => changeDevice('choose')}>
                  {t('common.install.changeDevice')}
                </Button>}
              </section>}
          </div>
        </section>
      </div>
    </main>
  )
}
