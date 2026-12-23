import { useUiTranslation } from '@/shared/i18n/locale'
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { useLocation, useNavigate } from 'react-router-dom'
import {
  ArrowLeft, BookUser, CalendarDays, Check, Clock3, Languages, MessageCircle,
  PhoneIncoming, PhoneMissed, PhoneOutgoing,
  RefreshCw, Search, Settings2, ShieldCheck, Users, X,
} from 'lucide-react'
import type { Conversation } from '../../chat'
import UserAvatar from '../../../shared/ui/UserAvatar'
import useSlidingPill from '../../../shared/ui/useSlidingPill'
import { CallHeaderActions } from './CallManager'
import { getCallHistory, type CallHistoryEntry, type CallRequest } from '../lib/calls'
import { callOutcome, createCallDateFormatter, formatDuration, latestCallDuration } from '../utils/call-history'
import { useLatest } from '../../../shared/hooks/useLatest'
import { useScopedState } from '../../../shared/hooks/useScopedState'
import '../styles/call-center.css'

type View = 'history' | 'directory' | 'settings'
type Filter = 'all' | 'missed' | 'outgoing' | 'group'
type Props = {
  request: CallRequest
  userId: number
  token: string
  conversations: Conversation[]
  targetLanguage: string
  directoryContent: ReactNode
  directoryQuery: string
  mobileSearch?: { query: string; onQuery: (value: string) => void }
  onDirectoryQueryChange: (value: string) => void
  onDirectoryOpen: () => void
  onNavigate: (tab: 'feed' | 'chat' | 'contacts') => void
  onOpenChat: (id: number) => void
  embedded?: boolean
  /** Render history or translation settings inside the unified contacts screen. */
  contactMode?: 'history' | 'settings'
  onContactModeChange?: (view: View) => void
}

const ENABLE_KEY = 'chatnet.call.translation.autostart.v1'
const LANGUAGE_KEY = 'chatnet.call.target-language.v1'
const CAPTION_KEY = 'chatnet.call.subtitle-mode.v1'


export default function CallCenter({ request, userId, token, conversations, targetLanguage, directoryContent, directoryQuery, mobileSearch, onDirectoryQueryChange, onDirectoryOpen, onNavigate, onOpenChat, embedded = false, contactMode, onContactModeChange }: Props) {
  const trUi = useUiTranslation()

  const requestRef = useLatest(request)
  const location = useLocation()
  const navigate = useNavigate()
  const [localView, setLocalView] = useState<View>('history')
  const view: View = contactMode ?? (embedded && location.pathname.startsWith('/calls')
    ? location.pathname === '/calls/directory' ? 'directory'
      : location.pathname === '/calls/translation' ? 'settings' : 'history'
    : localView)
  const previousViewRef = useRef<Exclude<View, 'settings'>>('history')
  // Browser Back/Forward can change the active tab without going through showView.
  useEffect(() => {
    if (view !== 'settings') previousViewRef.current = view
  }, [view])
  const [filter, setFilter] = useState<Filter>('all')
  const { hostRef: viewPillSetHost, activeRef: viewPillSetActive, pillRef: viewPillSetPill } = useSlidingPill<HTMLDivElement>(view === 'directory' ? 'directory' : 'history')
  const { hostRef: filterPillSetHost, activeRef: filterPillSetActive, pillRef: filterPillSetPill } = useSlidingPill<HTMLDivElement>(filter)
  const [localQuery, setLocalQuery] = useState('')
  const query = mobileSearch?.query ?? localQuery
  const setQuery = mobileSearch?.onQuery ?? setLocalQuery
  const effectiveDirectoryQuery = mobileSearch?.query ?? directoryQuery
  const changeDirectoryQuery = mobileSearch?.onQuery ?? onDirectoryQueryChange
  const [entries, setEntries] = useState<CallHistoryEntry[]>([])
  const [refreshId, setRefreshId] = useState(0)
  // null while the current request is in flight, then '' or its error message.
  const [loadResult, setLoadResult] = useScopedState<string | null>(`${token}:${refreshId}`, null)
  const loading = loadResult === null
  const error = loadResult ?? ''
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [mobileDetailsOpen, setMobileDetailsOpen] = useState(false)
  const [isMobileLayout, setIsMobileLayout] = useState(() => typeof window !== 'undefined' && window.matchMedia('(max-width: 760px)').matches)
  const detailPanelRef = useRef<HTMLElement>(null)
  const detailCloseRef = useRef<HTMLButtonElement>(null)
  const selectedTriggerRef = useRef<HTMLButtonElement | null>(null)
  const [autoTranslation, setAutoTranslation] = useState(() => localStorage.getItem(ENABLE_KEY) === 'true')
  const [language, setLanguage] = useState(() => localStorage.getItem(LANGUAGE_KEY) || targetLanguage.split('-')[0] || 'vi')
  const [captionMode, setCaptionMode] = useState(() => localStorage.getItem(CAPTION_KEY) || 'both')
  const [availableLanguages, setAvailableLanguages] = useState<string[]>([])
  const [savingMessage, setSavingMessage] = useState('')

  // On mobile the app can return from a call or wake from a background tab.
  // Refresh completed calls when the view becomes visible again.
  useEffect(() => {
    const onVisible = () => {
      if (document.visibilityState === 'visible') setRefreshId((value) => value + 1)
    }
    document.addEventListener('visibilitychange', onVisible)
    return () => document.removeEventListener('visibilitychange', onVisible)
  }, [])

  useEffect(() => {
    let cancelled = false
    getCallHistory(requestRef.current).then((items) => {
      if (!cancelled) {
        if (!Array.isArray(items)) throw new Error('Dữ liệu lịch sử cuộc gọi không hợp lệ.')
        setEntries(items)
        setLoadResult('')
      }
    }).catch((cause) => {
      if (!cancelled) setLoadResult(cause instanceof Error ? cause.message : 'Không thể tải lịch sử cuộc gọi.')
    })
    return () => { cancelled = true }
  }, [token, refreshId, requestRef, setLoadResult])

  useEffect(() => {
    let cancelled = false
    requestRef.current('/api/calls/translation/languages').then(async (response) => {
      if (!response.ok) return
      const body = await response.json() as { languages?: string[] }
      if (!cancelled && Array.isArray(body.languages)) setAvailableLanguages(body.languages)
    }).catch(() => undefined)
    return () => { cancelled = true }
  }, [requestRef, token])

  useEffect(() => {
    const mediaQuery = window.matchMedia('(max-width: 760px)')
    const updateLayout = () => {
      setIsMobileLayout(mediaQuery.matches)
      if (!mediaQuery.matches) setMobileDetailsOpen(false)
    }
    updateLayout()
    mediaQuery.addEventListener('change', updateLayout)
    return () => mediaQuery.removeEventListener('change', updateLayout)
  }, [])

  const closeMobileDetails = () => {
    setMobileDetailsOpen(false)
    selectedTriggerRef.current?.focus()
  }

  useEffect(() => {
    if (!isMobileLayout || !mobileDetailsOpen) return
    detailCloseRef.current?.focus()
    const handleKeyDown = (event: KeyboardEvent) => {
      if (event.key === 'Escape') {
        event.preventDefault()
        setMobileDetailsOpen(false)
        selectedTriggerRef.current?.focus()
      }
      if (event.key === 'Tab') {
        const focusable = detailPanelRef.current?.querySelectorAll<HTMLElement>(
          'button:not([disabled]), a[href], [tabindex]:not([tabindex="-1"])',
        )
        if (!focusable?.length) return
        if (event.shiftKey && document.activeElement === focusable[0]) {
          event.preventDefault()
          focusable[focusable.length - 1].focus()
        } else if (!event.shiftKey && document.activeElement === focusable[focusable.length - 1]) {
          event.preventDefault()
          focusable[0].focus()
        }
      }
    }
    document.addEventListener('keydown', handleKeyDown)
    return () => document.removeEventListener('keydown', handleKeyDown)
  }, [isMobileLayout, mobileDetailsOpen])

  const conversationMap = useMemo(() => new Map(conversations.map((item) => [item.id, item])), [conversations])
  const missed = (item: CallHistoryEntry) => callOutcome(item, userId) === 'Gọi nhỡ'
  const month = new Date().getMonth()
  const year = new Date().getFullYear()
  const monthCount = entries.filter((item) => {
    const date = new Date(item.createdAt)
    return date.getMonth() === month && date.getFullYear() === year
  }).length
  const missedCount = entries.filter(missed).length
  const filtered = entries.filter((entry) => {
    if (filter === 'missed' && !missed(entry)) return false
    if (filter === 'outgoing' && entry.createdBy !== userId) return false
    if (filter === 'group' && !entry.isGroup) return false
    const name = conversationMap.get(entry.conversationId)?.name || String(entry.conversationId)
    return name.toLocaleLowerCase('vi-VN').includes(query.trim().toLocaleLowerCase('vi-VN'))
  })
  const selected = filtered.find((item) => item.id === selectedId) || filtered[0] || null
  const languageLabels: Record<string, string> = {
    vi: 'Tiếng Việt', en: 'English (United States)', ja: '日本語 (Nhật)', ko: '한국어 (Hàn)',
    'zh-Hans': '中文 (Giản thể)', fr: 'Français (Pháp)', de: 'Deutsch (Đức)',
    es: 'Español (Tây Ban Nha)', pt: 'Português', hi: 'हिन्दी', th: 'ภาษาไทย',
  }
  const languages = Array.from(new Set([language, ...availableLanguages]))
  const saveSettings = () => {
    try {
      localStorage.setItem(ENABLE_KEY, String(autoTranslation))
      localStorage.setItem(LANGUAGE_KEY, language)
      localStorage.setItem(CAPTION_KEY, captionMode)
      setSavingMessage('Đã lưu cài đặt trên thiết bị này. Áp dụng từ cuộc gọi tiếp theo.')
    } catch {
      setSavingMessage('Không thể lưu trên thiết bị. Hãy kiểm tra quyền lưu trữ của trình duyệt.')
    }
  }
  const showView = (next: View) => {
    setMobileDetailsOpen(false)
    if (!contactMode && next === 'directory' && view !== 'settings' && view !== 'directory') onDirectoryOpen()
    if (view === 'directory' && next !== 'directory' && next !== 'settings') onDirectoryQueryChange('')
    if (next === 'settings' && view !== 'settings') previousViewRef.current = view
    if (view === 'settings' && next !== 'settings') {
      setAutoTranslation(localStorage.getItem(ENABLE_KEY) === 'true')
      setLanguage(localStorage.getItem(LANGUAGE_KEY) || targetLanguage.split('-')[0] || 'vi')
      setCaptionMode(localStorage.getItem(CAPTION_KEY) || 'both')
    }
    if (contactMode && onContactModeChange) onContactModeChange(next)
    else if (embedded) {
      const path = next === 'history' ? '/calls/history'
        : next === 'directory' ? '/calls/directory' : '/calls/translation'
      if (location.pathname !== path) navigate(path)
    } else setLocalView(next)
    setQuery('')
    setSavingMessage('')
  }

  const formatCallDate = createCallDateFormatter()

  return (
    <div className={'call-center' + (embedded ? ' is-embedded' : '') + (contactMode ? ' is-contact-panel' : '')}>
      <aside className="call-center-sidebar" aria-label={trUi("common.ui.navigationNamed", { v1: "Sovo" })}>
        <div className="call-center-brand">
          <img className="call-center-logo" src="/soco-mark.svg" width="40" height="40" alt="" /><span><strong>Sovo</strong><small>ChatNet · Kết nối cộng đồng</small></span>
        </div>
        <nav className="call-center-navigation" aria-label={trUi("common.ui.navigation")}>
          <button type="button" onClick={() => onNavigate('feed')}><span className="call-nav-symbol"><CalendarDays size={19} /></span>{trUi("feed.feed")}</button>
          <button type="button" onClick={() => onNavigate('chat')}><span className="call-nav-symbol"><MessageCircle size={19} /></span>{trUi("chat.messages")}</button>
          <button type="button" onClick={() => onNavigate('contacts')}><span className="call-nav-symbol"><Users size={19} /></span>{trUi("contacts.friends")}</button>
          <button type="button" className={view === 'directory' ? 'active' : ''} onClick={() => showView('directory')}><span className="call-nav-symbol"><BookUser size={19} /></span>{trUi("contacts.directory")}</button>
          <button type="button" className={view === 'history' ? 'active' : ''} onClick={() => showView('history')}><span className="call-nav-symbol"><Clock3 size={19} /></span>{trUi("calls.history")}</button>
          <button type="button" className={view === 'settings' ? 'active' : ''} onClick={() => showView('settings')}><span className="call-nav-symbol"><Languages size={19} /></span>{trUi("chat.aiTranslation")}</button>
        </nav>
        <div className="call-center-sidebar-foot"><ShieldCheck size={18} />{trUi("calls.encryptedE2EE")}</div>
      </aside>

      <div className="call-center-workspace">
        {!(mobileSearch && contactMode) && <header className="call-center-header">
          <div className="call-center-heading">
            <h1>{view === 'history' ? trUi("calls.history") : view === 'directory' ? trUi("contacts.directory") : trUi("chat.aiSettings")}</h1>
            <p>{view === 'history' ? 'Cuộc gọi nhỡ, đã nhận và đã thực hiện' : view === 'directory' ? 'Bạn bè, nhóm và các cuộc trò chuyện' : 'Điều chỉnh phụ đề trong cuộc gọi'}</p>
          </div>
          <div className="call-center-header-actions">
            <div ref={viewPillSetHost} className="call-center-tabs sliding-pill-host" role="group" aria-label={trUi("common.ui.callScreen")}>
              {view !== 'settings' && <span ref={viewPillSetPill} className="sliding-pill call-tabs-active-pill" aria-hidden="true" />}
              <button ref={view === 'history' ? viewPillSetActive : undefined} type="button" className={view === 'history' ? 'active' : ''} aria-pressed={view === 'history'} onClick={() => showView('history')}><Clock3 size={15} />{trUi("calls.historyShort")}</button>
              <button ref={view === 'directory' ? viewPillSetActive : undefined} type="button" className={view === 'directory' ? 'active' : ''} aria-pressed={view === 'directory'} onClick={() => showView('directory')}><BookUser size={15} />{trUi("contacts.directory")}</button>
            </div>
            {!mobileSearch && view !== 'settings' && <label className={'call-center-search' + (view === 'directory' ? ' call-center-directory-search' : '')}><Search size={18} /><input value={view === 'directory' ? effectiveDirectoryQuery : query} onChange={(event) => view === 'directory' ? changeDirectoryQuery(event.target.value) : setQuery(event.target.value)} placeholder={view === 'directory' ? trUi("common.ui.searchDirectory") : trUi("common.ui.searchSocco")} aria-label={view === 'directory' ? trUi("contacts.searchContacts") : trUi("common.ui.findConversation")} />{(view === 'directory' ? effectiveDirectoryQuery : query) && <button type="button" onClick={() => view === 'directory' ? changeDirectoryQuery('') : setQuery('')} aria-label={trUi("common.clearSearch")}><X size={14} /></button>}</label>}
            <button type="button" className="call-center-settings-trigger" onClick={() => showView(view === 'settings' ? previousViewRef.current : 'settings')} title={view === 'settings' ? trUi("calls.backHistory") : trUi("chat.aiSettings")} aria-label={view === 'settings' ? trUi("calls.backHistory") : trUi("chat.aiSettings")}>{view === 'settings' ? <ArrowLeft size={20} /> : <Settings2 size={20} />}</button>
          </div>
        </header>}

        {view === 'directory' && <div className="call-center-content call-center-directory">{directoryContent}</div>}

        {view === 'history' && (
          <div className="call-center-content call-center-history">
            <div className="call-history-layout">
              <div className="call-history-main-column">
                <section className="call-center-stats" aria-label={trUi("common.ui.callHistoryStats")}>
                  <div><strong>{monthCount}</strong><span>Cuộc gọi tháng này</span></div>
                  <div><strong className="danger">{missedCount}</strong><span>{trUi("calls.missed")}</span></div>
                  <div><strong className="teal">{latestCallDuration(entries)}</strong><span>Thời lượng cuộc gọi gần nhất</span></div>
                </section>
                <div ref={filterPillSetHost} className="call-center-filters sliding-pill-host" role="group" aria-label={trUi("calls.historyFilter")}>
                  <span ref={filterPillSetPill} className="sliding-pill call-filters-active-pill" aria-hidden="true" />
                  {([['all', 'Tất cả'], ['missed', 'Gọi nhỡ'], ['outgoing', 'Đã gọi'], ['group', 'Gọi nhóm']] as const).map(([id, label]) =>
                    <button ref={filter === id ? filterPillSetActive : undefined} key={id} type="button" className={filter === id ? 'active' : ''} aria-pressed={filter === id} onClick={() => setFilter(id)}>{label}</button>)}
                  <button type="button" className="call-center-refresh" onClick={() => setRefreshId((n) => n + 1)} disabled={loading} aria-label={trUi("chat.historyReload")} title={trUi("chat.historyReload")}><RefreshCw size={17} /></button>
                </div>
                  <section className="call-history-list call-center-card" aria-label={trUi("calls.historyList")}>
                  <h2>{trUi("calls.recent")}</h2>

                  {!loading && error && <div className="call-center-state" role="alert"><strong>{trUi("calls.historyError")}</strong><p>{error}</p><button type="button" onClick={() => setRefreshId((n) => n + 1)}>{trUi("common.retry")}</button></div>}
                  {!loading && !error && filtered.length === 0 && <div className="call-center-state"><PhoneMissed size={31} /><strong>{query || filter !== 'all' ? trUi("common.noMatching") : trUi("calls.noCalls")}</strong><p>Lịch sử thật từ máy chủ sẽ xuất hiện tại đây khi bạn thực hiện cuộc gọi.</p><button type="button" onClick={() => showView('directory')}>{trUi("contacts.openContacts")}</button></div>}
                  {!loading && !error && filtered.map((entry) => {
                    const conversation = conversationMap.get(entry.conversationId)
                    const isMissed = missed(entry)
                    const duration = formatDuration(entry)
                    return (
                      <button type="button" key={entry.id} className={'call-history-item' + (selected?.id === entry.id && (!isMobileLayout || mobileDetailsOpen) ? ' selected' : '')} onClick={(event) => {
                        setSelectedId(entry.id)
                        if (isMobileLayout) {
                          selectedTriggerRef.current = event.currentTarget
                          setMobileDetailsOpen(true)
                        }
                      }} aria-pressed={selected?.id === entry.id && (!isMobileLayout || mobileDetailsOpen)}>
                        <UserAvatar name={conversation?.name || 'Cuộc trò chuyện'} username={conversation?.otherUsername} group={entry.isGroup} className="call-history-avatar" />
                        <span className="call-history-main"><strong>{conversation?.name || 'Cuộc trò chuyện #' + entry.conversationId}</strong><small className={isMissed ? 'missed' : ''}>{entry.isGroup ? 'Nhóm · ' : ''}{entry.mediaType === 'video' ? 'Video' : trUi("calls.voiceCall")} · {callOutcome(entry, userId)}{' · ' + duration}</small></span>
                        <span className="call-history-time">{formatCallDate(entry.createdAt)}</span>
                        {isMissed ? <PhoneMissed size={19} className="call-history-icon" /> : entry.createdBy === userId ? <PhoneOutgoing size={19} className="call-history-icon" /> : <PhoneIncoming size={19} className="call-history-icon" />}
                      </button>
                    )
                  })}
                  <small className="call-center-limit">Hiển thị tối đa 100 cuộc gọi gần nhất mà bạn có quyền truy cập.</small>
                </section>
              </div>
              {isMobileLayout && mobileDetailsOpen && <button type="button" tabIndex={-1} className="call-detail-scrim" onClick={closeMobileDetails} aria-label={trUi("calls.closeDetail")} />}
              <aside
                ref={detailPanelRef}
                className={'call-history-details call-center-card' + (isMobileLayout && mobileDetailsOpen ? ' is-open' : '')}
                role={isMobileLayout && mobileDetailsOpen ? 'dialog' : undefined}
                aria-modal={isMobileLayout && mobileDetailsOpen ? true : undefined}
                aria-labelledby="call-detail-title"
              >
                <div className="call-detail-heading">
                  <h2 id="call-detail-title">{trUi("calls.detail")}</h2>
                  <button type="button" ref={detailCloseRef} className="call-detail-close" onClick={closeMobileDetails} aria-label={trUi("calls.closeDetail")}><X size={20} /></button>
                </div>
                {selected && !error ? (() => {
                  const conversation = conversationMap.get(selected.conversationId)
                  return <div className="call-detail-body">
                    <UserAvatar name={conversation?.name || 'Cuộc trò chuyện'} username={conversation?.otherUsername} group={selected.isGroup} className="call-detail-avatar" />
                    <h3>{conversation?.name || 'Cuộc trò chuyện #' + selected.conversationId}</h3>
                    <p className={missed(selected) ? 'missed' : 'success'}>{selected.mediaType === 'video' ? 'Video' : trUi("calls.voiceCall")} · {callOutcome(selected, userId)}</p>
                    <dl>
                      <div><dt>{trUi("calls.startTime")}</dt><dd>{formatCallDate(selected.createdAt)}</dd></div>
                      <div><dt>{trUi("calls.duration")}</dt><dd>{formatDuration(selected)}</dd></div>
                      <div><dt>{trUi("calls.participants")}</dt><dd>{selected.participantCount} người đã kết nối</dd></div>
                      <div><dt>{trUi("calls.type")}</dt><dd>{selected.isGroup ? 'Cuộc gọi nhóm' : trUi("profile.personal")}</dd></div>
                    </dl>
                    {conversation ? <div className="call-detail-actions"><CallHeaderActions conversationId={selected.conversationId} /><button type="button" aria-label={trUi("settings.openMessages")} title={trUi("settings.openMessages")} onClick={() => { setMobileDetailsOpen(false); onOpenChat(selected.conversationId) }}><MessageCircle className="call-detail-open-chat-icon" size={19} /><span className="call-detail-open-chat-label">{trUi("settings.openMessages")}</span></button></div> : <p className="call-detail-unavailable">Tải cuộc trò chuyện tương ứng trong Tin nhắn để gọi lại.</p>}
                  </div>
                })() : <div className="call-center-state"><Clock3 size={30} /><p>Chọn một cuộc gọi để xem chi tiết.</p></div>}
              </aside>
            </div>
          </div>
        )}

        {view === 'settings' && <div className="call-center-content">
          <div className="call-settings-layout">
            <section className="call-settings-form call-center-card">
              <div className="call-center-section-intro"><div><h2><Languages size={22} />{trUi("calls.realtimeTranslation")}</h2><p>Nghe và đọc phụ đề bằng ngôn ngữ phù hợp.</p></div></div>
              <label className="call-setting-switch"><span><strong>Tự động bật dịch AI khi tham gia cuộc gọi</strong><small>Chỉ gửi giọng nói tới AI khi từng người tham gia cho phép.</small></span><input type="checkbox" checked={autoTranslation} onChange={(event) => setAutoTranslation(event.target.checked)} /></label>
              <label className="call-setting-field"><strong>{trUi("calls.spokenLanguage")}</strong><select value="auto" disabled><option value="auto">{trUi("calls.spokenAuto")}</option></select></label>
              <label className="call-setting-field"><strong>{trUi("calls.targetLanguage")}</strong><select value={language} onChange={(event) => setLanguage(event.target.value)}>{languages.map((code) => <option key={code} value={code}>{languageLabels[code] || code}</option>)}</select><small>Danh sách ngôn ngữ do dịch vụ dịch cung cấp.</small></label>
              <label className="call-setting-field"><strong>{trUi("calls.subtitleMode")}</strong><select value={captionMode} onChange={(event) => setCaptionMode(event.target.value)}><option value="both">{trUi("calls.originalTranslated")}</option><option value="translated">{trUi("calls.translatedOnly")}</option></select></label>
              <label className="call-setting-field"><strong>{trUi("calls.translationVoice")}</strong><select disabled value="off"><option value="off">{trUi("calls.noSpeech")}</option></select></label>
              <div className="call-setting-actions"><button type="button" className="call-setting-cancel" onClick={() => showView('history')}><X size={17} />{trUi("common.cancel")}</button><button type="button" className="call-setting-save" onClick={saveSettings}><Check size={17} />{trUi("calls.apply")}</button></div>
              {savingMessage && <p className="call-setting-feedback" role="status">{savingMessage}</p>}
            </section>
            <aside className="call-settings-aside">
              <section className="call-center-card"><h2>{trUi("calls.subtitlePreview")}</h2><p>Minh họa cách hiển thị trong cuộc gọi khi bật dịch.</p><div className="call-caption-preview"><div className="call-preview-speaker"><span className="call-preview-avatar">A</span><span><strong>{trUi("calls.participants")}</strong><small>ĐANG NÓI</small></span></div>{captionMode === 'both' && <div className="call-preview-original">Hi! Can you hear me?</div>}<div className="call-preview-translated"><small>BẢN DỊCH · VIỆT</small>Chào! Bạn nghe thấy mình không?</div></div></section>
              <section className="call-center-card call-settings-privacy"><h2><ShieldCheck size={20} />{trUi("calls.dataTransparency")}</h2><p>Để dịch giọng nói, mỗi người nói phải đồng ý cho phép xử lý âm thanh trong cuộc gọi. Có thể thu hồi quyền bất kỳ lúc nào.</p><small>Độ trễ dịch có thể thay đổi tùy mạng và thiết bị.</small></section>
            </aside>
          </div>
        </div>}
      </div>
    </div>
  )
}