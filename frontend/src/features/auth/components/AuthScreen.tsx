import { useEffect, useRef, useState, type FormEvent } from 'react'
import { UiLocaleContext, createUiTranslator, resolveUiCopyLocale } from '../../../shared/i18n/locale'
import { APP_LOCALES, APP_LOCALE_LABELS, normalizeAppLocale } from '../../../shared/i18n/supportedLocales'
import {
  ArrowLeft,
  ArrowRight,
  Check,
  Heart,
  Languages,
  LockKeyhole,
  Mail,
  MessageCircle,
  MessageSquare,
  ShieldCheck,
  Sparkles,
  TrendingUp,
  Video,
  X,
  Zap,
} from 'lucide-react'
import { loadAppLocalePreference, saveAppLocalePreference } from '../../i18n'
import type { useAuthFlow } from '../hooks/useAuthFlow'
import AuthSetup from './AuthSetup'

type Props = ReturnType<typeof useAuthFlow>

// Border and focus ring live here, not in legacy CSS, so aria-invalid can override them.
const fieldInputClass = 'border border-[rgb(226_232_240/0.9)] focus:border-[rgb(59_130_246)] focus:ring-3 focus:ring-[rgb(59_130_246/0.15)] aria-invalid:border-destructive aria-invalid:ring-3 aria-invalid:ring-destructive/12'

export default function AuthScreen({
  authMode, setAuthMode, registerStep,
  authEmail, setAuthEmail, rememberEmail, setRememberEmail,
  verificationEmail, otpCode, setOtpCode, otpSecondsLeft, authError, authLoading,
  submitAuth, verifyOTP, resendOTP, resetRegistration, finishSetup,
}: Props) {
  const [validationAttempted, setValidationAttempted] = useState(false)
  const [dialogOpen, setDialogOpen] = useState(true)
  const dialogRef = useRef<HTMLDialogElement>(null)
  const reopenRef = useRef<HTMLButtonElement>(null)
  const [mobileLocale, setMobileLocale] = useState(() => {
    try { return normalizeAppLocale(loadAppLocalePreference()) } catch { return normalizeAppLocale(null) }
  })
  const locale = resolveUiCopyLocale(mobileLocale)
  const trUi = createUiTranslator(locale)
  const source = createUiTranslator('vi')
  const knownAuthError = (['auth.loginInvalid', 'auth.loginFailed', 'auth.networkFailed', 'auth.otpInvalid', 'auth.verifyFailed', 'auth.verificationExpired', 'auth.invalidResend', 'auth.resendFailed'] as const).find(key => source(key) === authError)
  const displayAuthError = knownAuthError ? trUi(knownAuthError) : authError
  useEffect(() => { document.documentElement.lang = locale === 'zh' ? 'zh-Hans' : locale }, [locale])
  useEffect(() => {
    const dialog = dialogRef.current
    if (!dialog) return
    if (dialogOpen && !dialog.open) {
      dialog.showModal()
      dialog.focus({ preventScroll: true })
    }
    if (!dialogOpen && dialog.open) {
      dialog.close()
      reopenRef.current?.focus()
    }
  }, [dialogOpen])
  const isOTP = registerStep === 'otp'
  const isSetup = registerStep === 'setup'
  const emailError = !authEmail.trim() ? trUi('auth.emailRequired')
    : /^\S+@\S+\.\S+$/.test(authEmail.trim()) ? '' : trUi('auth.emailInvalid')
  const showEmailError = validationAttempted && Boolean(emailError)
  const handleSubmit = (event: FormEvent<HTMLFormElement>) => {
    setValidationAttempted(true)
    if (emailError) {
      event.preventDefault()
      return
    }
    void submitAuth(event)
  }
  const switchMode = (next: 'login' | 'register') => {
    setValidationAttempted(false)
    setAuthMode(next)
    resetRegistration()
  }
  const closeDialog = () => {
    if (authLoading) return
    switchMode('login')
    setDialogOpen(false)
  }

  return (
    <UiLocaleContext.Provider value={{ locale }}>
    <main className={`auth-layout ${isOTP || isSetup ? 'auth-layout--secondary' : 'auth-layout--login'}`}>
      <div className="auth-bg-ambient" aria-hidden="true">
        <div className="auth-bg-gradient" />
        <div className="auth-orb auth-orb--blue" />
        <div className="auth-orb auth-orb--purple" />
      </div>

      <aside className={`auth-hero ${dialogOpen ? 'max-md:invisible' : ''}`}>
        <div className="auth-brand">
          <div className="auth-brand-identity">
            <div className="auth-brand-logo-wrap">
              <img className="auth-logo-svg" src="/soco-mark.svg" alt="" />
            </div>
            <div className="auth-brand-meta">
              <div className="auth-brand-title-row">
                <strong>Sovo</strong>
                <span className="auth-online-dot" aria-hidden="true" />
              </div>
              <p className="auth-brand-sub">{trUi("auth.brandSubtitle")}</p>
            </div>
          </div>
          <div className="auth-brand-signal">
            <span className="auth-pulse-dot" aria-hidden="true" />
            <span>120K+ người dùng năng động</span>
          </div>
        </div>

        <div className="auth-hero-content">
          {isOTP ? (
            <div className="auth-state-hero">
              <span className="auth-hero-symbol"><ShieldCheck size={28} strokeWidth={1.8} /></span>
              <h1>{trUi("auth.safeConnect")}</h1>
              <p>{trUi("auth.verifyPrompt")}</p>
            </div>
          ) : isSetup ? (
            <div className="auth-state-hero">
              <span className="auth-hero-symbol"><MessageCircle size={29} strokeWidth={1.8} /></span>
              <h1>{trUi("auth.together")}</h1>
              <p>{trUi("auth.setupPrompt")}</p>
            </div>
          ) : (
            <div className="auth-showcase-grid">
              <div className="auth-showcase-copy">
                <div className="auth-badge-pill">
                  <Sparkles size={14} aria-hidden="true" />
                  <span>Next-Gen Global Social Community</span>
                </div>
                <h1>
                  Understand.<br />
                  <span className="auth-gradient-text">Connect.</span><br />
                  Together.
                </h1>
                <p>{trUi("auth.hero")}</p>
                <div className="auth-feature-icons" aria-hidden="true">
                  <span className="auth-feature-icon auth-feature-icon--blue"><Languages size={18} /></span>
                  <span className="auth-feature-icon auth-feature-icon--emerald"><Zap size={18} /></span>
                  <span className="auth-feature-icon auth-feature-icon--pink"><Heart size={18} /></span>
                </div>
              </div>

              <div className="auth-hero-visual">
                <div className="auth-hero-halo" aria-hidden="true" />
                <div className="auth-hero-rings" aria-hidden="true">
                  <div className="auth-ring auth-ring--outer" />
                  <div className="auth-ring auth-ring--inner" />
                </div>

                <img
                  src="/login-hero.png"
                  alt="Sovo Member"
                  className="auth-hero-img"
                />

                {/* Floating Social & Feature Badges */}
                <div className="auth-float-badge auth-float-badge--chat" aria-hidden="true">
                  <MessageCircle size={20} color="#ffffff" />
                </div>
                <div className="auth-float-badge auth-float-badge--heart" aria-hidden="true">
                  <Heart size={18} color="#ffffff" fill="#ffffff" />
                </div>
                <div className="auth-float-badge auth-float-badge--lang" aria-hidden="true">
                  <Languages size={18} color="#ffffff" />
                </div>

                {/* Floating Chat Bubble */}
                <div className="auth-float-bubble auth-float-bubble--msg" aria-hidden="true">
                  <Sparkles size={13} className="auth-bubble-sparkle" />
                  <span>{trUi("auth.instantAI")}</span>
                </div>

                {/* Preserved Floating Metrics Cards */}
                <div className="auth-floating-card auth-floating-card--top">
                  <div className="auth-floating-icon auth-floating-icon--green">
                    <TrendingUp size={16} />
                  </div>
                  <div className="auth-floating-copy">
                    <strong>120K+ Tương tác</strong>
                    <small>Đa văn hóa toàn cầu</small>
                  </div>
                </div>
                <div className="auth-floating-card auth-floating-card--bottom">
                  <div className="auth-floating-icon auth-floating-icon--blue">
                    <MessageSquare size={18} />
                  </div>
                  <div className="auth-floating-copy">
                    <strong>24/7 AI Tương tác</strong>
                    <small>Hỗ trợ kết nối tức thì</small>
                  </div>
                </div>
              </div>
            </div>
          )}
        </div>

      </aside>

      <section className="auth-content items-center overflow-x-hidden overflow-y-auto lg:min-h-0 lg:[@media(max-height:820px)]:items-start" aria-label={isSetup ? trUi("auth.setup") : isOTP ? trUi("auth.verifyEmail") : trUi("auth.signInAndUp")}>
        {!dialogOpen && (
          <button ref={reopenRef} type="button" className="auth-submit max-w-xs" onClick={() => setDialogOpen(true)}>
            {trUi("auth.signIn")}
          </button>
        )}
        <dialog ref={dialogRef} tabIndex={-1} aria-labelledby="auth-dialog-title"
          className="fixed inset-0 m-auto max-h-[calc(100dvh_-_2rem)] w-[calc(100%_-_2rem)] max-w-sm overflow-y-auto rounded-ui-lg border border-border bg-card px-0 pt-0 pb-3 text-foreground shadow-xl outline-none backdrop:bg-slate-950/35 [@media(max-height:650px)]:max-h-[calc(100dvh_-_1rem)] [@media(max-height:650px)]:pb-1"
          onCancel={event => { event.preventDefault(); closeDialog() }}>
          <div className="relative flex w-full flex-col items-center gap-3 [@media(max-height:650px)]:gap-2">
            <span id="auth-dialog-title" className="sr-only">
              {isSetup ? trUi("auth.setup") : isOTP ? trUi("auth.verifyEmail") : authMode === 'login' ? trUi("auth.signIn") : trUi("auth.createAccount")}
            </span>
            <button type="button" disabled={authLoading} aria-label={trUi("common.ui.closeDialog")} onClick={closeDialog}
              className="absolute top-2 right-2 z-10 inline-flex size-9 cursor-pointer items-center justify-center rounded-ui-sm border-0 bg-transparent text-muted-foreground hover:bg-accent focus-visible:outline-2 focus-visible:outline-ring disabled:opacity-50">
              <X size={18} aria-hidden="true" />
            </button>
            <div className={`w-full ${isSetup ? 'pt-10' : ''}`}>
        {isSetup ? (
          <AuthSetup locale={mobileLocale} onLocaleChange={next => { setMobileLocale(next); saveAppLocalePreference(next) }} onComplete={finishSetup} />
        ) : isOTP ? (
          <form className="auth-card auth-otp-card" onSubmit={verifyOTP}>
            <button type="button" className="auth-back" onClick={resetRegistration} disabled={authLoading} aria-label={trUi("auth.backEmail")}>
              <ArrowLeft size={20} />
            </button>
            <div className="auth-otp-emblem"><Mail size={26} strokeWidth={1.7} /></div>
            <h2 className="pr-10">{trUi("auth.verifyEmail")}</h2>
            <p className="auth-otp-description">{trUi("auth.otpSent") + ' '}<strong>{verificationEmail || trUi("auth.yourEmail")}</strong></p>
            <label className="auth-otp-label" htmlFor="auth-otp-code">{trUi("auth.codeLabel")}</label>
            <div className="auth-code-cells">
              {Array.from({ length: 6 }, (_, index) => (
                <span key={index} className={otpCode.length === index ? 'is-next' : ''} aria-hidden="true">{otpCode[index] || ''}</span>
              ))}
              <input id="auth-otp-code" type="text" inputMode="numeric" autoComplete="one-time-code"
                value={otpCode} onChange={(event) => setOtpCode(event.target.value.replace(/\D/g, '').slice(0, 6))}
                maxLength={6} pattern="[0-9]{6}" autoFocus required disabled={authLoading}
                aria-label={trUi("auth.codeAria")} />
            </div>
            <p className="auth-otp-countdown" aria-live="off">
              {otpSecondsLeft > 0
                ? trUi('auth.otpTime', { time: `${String(Math.floor(otpSecondsLeft / 60)).padStart(2, '0')}:${String(otpSecondsLeft % 60).padStart(2, '0')}` })
                : trUi("auth.otpExpired")}
            </p>
            {authError && <div className="auth-alert" role="alert">{displayAuthError}</div>}
            <button className="auth-submit" type="submit" disabled={authLoading || otpCode.length !== 6 || otpSecondsLeft <= 0}>
              <Check size={18} /> <span>{trUi("auth.verifyContinue")}</span>
            </button>
            <div className="auth-otp-links">
              <button type="button" disabled={authLoading} onClick={() => void resendOTP()}>{trUi("auth.noCode") + ' '}<strong>{trUi("common.resend")}</strong>
              </button>
              <button type="button" disabled={authLoading} onClick={resetRegistration}>{trUi("auth.changeEmail")}</button>
            </div>
            <p className="auth-otp-safety"><ShieldCheck size={14} />{trUi("auth.otpSafety")}</p>
          </form>
        ) : (
          <form className={`auth-card auth-login-card auth-login-card--${authMode}${showEmailError ? ' lg:[@media(max-height:820px)]:mx-auto' : ''}`} noValidate onSubmit={handleSubmit}>
            <div className="pr-10 [&>h2]:m-0 [&>h2]:text-ui-page [&>h2]:font-black [&>h2]:text-foreground [&>p]:mt-1 [&>p]:mb-2 [&>p]:text-ui-caption [&>p]:text-muted-foreground [@media(max-height:650px)]:[&>p]:mb-0">
              <h2>{authMode === 'login' ? trUi("auth.welcome") : trUi("auth.createSocco")}</h2>
              <p>{authMode === 'login' ? trUi("auth.discoverCommunity") : trUi("auth.connectEmail")}</p>
            </div>
            <div className={`auth-tabs auth-tabs--${authMode}`} role="group" aria-label={trUi("auth.loginRegister")}>
              <button type="button" className={authMode === 'login' ? 'active' : ''} disabled={authLoading} onClick={() => switchMode('login')}>{trUi("auth.signIn")}</button>
              <button type="button" className={authMode === 'register' ? 'active' : ''} disabled={authLoading} onClick={() => switchMode('register')}>{trUi("auth.createAccount")}</button>
            </div>
            <label className="auth-field" htmlFor="auth-email">Email
              <input id="auth-email" className={fieldInputClass} type="email" value={authEmail}
                onChange={(event) => setAuthEmail(event.target.value)} placeholder="name@example.com"
                autoComplete="email" maxLength={254} required aria-invalid={showEmailError || undefined}
                aria-describedby={showEmailError ? 'auth-email-error' : undefined} />
              {showEmailError && <span id="auth-email-error" className="auth-field-error text-danger font-semibold tracking-normal normal-case" role="alert">{emailError}</span>}
            </label>

            <div className="mb-2 flex items-start gap-2 rounded-ui-sm border border-border bg-secondary/60 px-3 py-2 text-ui-caption text-muted-foreground [@media(max-height:650px)]:mb-0">
              <LockKeyhole size={18} className="hidden lg:block" aria-hidden="true" />
              <span>{authMode === 'register' ? trUi("auth.otpRegisterHint") : trUi("auth.otpLoginHint")}</span>
            </div>
            {authMode === 'login' && (
              <div className="auth-login-options">
                <label className="auth-remember">
                  <input type="checkbox" className="focus:ring-3 focus:ring-[rgb(37_99_235/0.07)]" checked={rememberEmail} onChange={(event) => setRememberEmail(event.target.checked)} />
                  <span>{trUi("auth.rememberEmail")}</span>
                </label>
              </div>
            )}
            {authError && <div className="auth-alert" role="alert">{displayAuthError}</div>}
            <button className="auth-submit" type="submit" disabled={authLoading}>
              <span>{authLoading ? trUi("auth.sending") : authMode === 'register' ? trUi("auth.sendVerify") : trUi("auth.sendOTP")}</span>
              <ArrowRight size={18} />
            </button>

            <div className="auth-login-bottom">
              <span className="auth-login-prompt">
                {authMode === 'login' ? trUi("auth.noAccount") : trUi("auth.hasAccount")}{' '}
                <button type="button" onClick={() => switchMode(authMode === 'login' ? 'register' : 'login')}>
                  {authMode === 'login' ? trUi("auth.registerEmail") : trUi("auth.signIn")}
                </button>
              </span>
              <button className="auth-login-bottom-mobile" type="button" onClick={() => switchMode(authMode === 'login' ? 'register' : 'login')}>
                {authMode === 'login' ? trUi("auth.createNewAccount") : trUi("auth.signIn")}
              </button>
            </div>
            <p className="auth-legal">{trUi("auth.legal")}</p>
          </form>
        )}
            </div>
            <label className="flex flex-wrap items-center justify-center gap-2 text-sm text-foreground" htmlFor="auth-mobile-language">
              {trUi("common.language")}
              <select id="auth-mobile-language" value={mobileLocale}
                className="min-h-11 rounded-ui-sm border border-border bg-card px-3 text-foreground"
                onChange={(event) => {
                  const nextLocale = normalizeAppLocale(event.target.value)
                  setMobileLocale(nextLocale)
                  try { saveAppLocalePreference(nextLocale) } catch { /* Locale preference is optional before login. */ }
                }}>
                {APP_LOCALES.map(code => <option key={code} value={code}>{APP_LOCALE_LABELS[code]}</option>)}
              </select>
            </label>
          </div>
        </dialog>
      </section>

      <footer className="auth-hero-footer">
        <span className="auth-footer-brand-desktop">© Sovo</span>
        <span className="auth-footer-brand-mobile">© Sovo</span>
      </footer>
    </main>
    </UiLocaleContext.Provider>
  )
}
