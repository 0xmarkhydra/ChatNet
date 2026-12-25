import { useUiTranslation } from '@/shared/i18n/locale'
import { useCallback, useEffect, useState } from 'react'
import { useLatest } from '../../../shared/hooks/useLatest'
import { ShieldCheck, RefreshCw } from 'lucide-react'
import PlaceReview from './PlaceReview'

type Report = {
  id: number
  targetType: 'post' | 'comment' | 'story' | 'community' | 'travel_entry' | 'travel_reply'
  targetId: number
  reporter: string
  reason: string
  preview: string
  status: string
  createdAt: string
}

type Props = {
  request: (path: string, options?: RequestInit) => Promise<Response>
  onRemoved: (type: Report["targetType"], id: number) => void
}

// Mounted only on Feed. Checks /api/feed/moderation/me before fetching reports.
// The backend independently checks database-granted moderator membership.
export default function FeedModeration({ request, onRemoved }: Props) {
  const trUi = useUiTranslation()

  const [allowed, setAllowed] = useState(false)
  const [open, setOpen] = useState(false)
  const [reports, setReports] = useState<Report[]>([])
  const [hasMore, setHasMore] = useState(false)
  const [busy, setBusy] = useState<number | null>(null)
  const [error, setError] = useState('')
  // The first load starts on mount, and the panel is hidden until it has confirmed access.
  const [loading, setLoading] = useState(true)
  const latestRequest = useLatest(request)

  const fetchReports = useCallback(() => {
    const check = async () => {
      const meRes = await latestRequest.current('/api/feed/moderation/me')
      if (!meRes.ok) return null
      const me = await meRes.json() as { moderator: boolean }
      if (!me.moderator) return null
      setAllowed(true)

      const response = await latestRequest.current('/api/feed/moderation/reports?limit=30')
      if (response.status === 403) return null
      if (!response.ok) throw new Error('Không tải được báo cáo. Vui lòng thử lại.')
      return await response.json() as Report[]
    }
    return check().then((items) => {
      if (!items) { setAllowed(false); return }
      setReports(items)
      setHasMore(items.length === 30)
    }).catch(() => {
      setError('Không tải được báo cáo. Vui lòng thử lại.')
    }).finally(() => setLoading(false))
  }, [latestRequest])

  function load() {
    setLoading(true)
    setError('')
    return fetchReports()
  }

  useEffect(() => { void fetchReports() }, [fetchReports])

  async function loadMore() {
    if (loading || !hasMore || !reports.length) return
    setLoading(true)
    setError('')
    try {
      const before = reports[reports.length - 1].id
      const response = await request('/api/feed/moderation/reports?limit=30&before=' + before)
      if (!response.ok) throw new Error('Không tải thêm được báo cáo.')
      const next = await response.json() as Report[]
      setHasMore(next.length === 30)
      setReports((current) => [...current, ...next.filter((item) => !current.some((old) => old.id === item.id))])
    } catch {
      setError('Không tải thêm được báo cáo.')
    } finally { setLoading(false) }
  }

  async function review(report: Report, decision: 'remove' | 'dismiss') {
    if (busy !== null) return
    if (decision === 'remove' && !window.confirm(report.targetType === 'community' ? trUi('feed.boardDelist') : 'Gỡ nội dung được báo cáo? Thao tác này không thể hoàn tác.')) return
    setBusy(report.id)
    setError('')
    try {
      const response = await request('/api/feed/moderation/reports/' + report.id, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ decision }),
      })
      if (!response.ok) {
        if (response.status === 403) setAllowed(false)
        throw new Error('Không xử lý được báo cáo. Vui lòng tải lại danh sách.')
      }
      setReports((current) => current.filter((item) => item.id !== report.id))
      // A removal resolves other reports on the same target as well.
      if (decision === 'remove') { onRemoved(report.targetType, report.targetId); void load() }
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Không thể xử lý báo cáo.')
    } finally { setBusy(null) }
  }

  if (!allowed) return null

  return (
    <section className="soco-moderation my-3 rounded-2xl border border-primary/20 bg-card p-3 text-foreground overlay-compact:p-2.5 [&_button]:inline-flex [&_button]:min-h-10 [&_button]:cursor-pointer [&_button]:items-center [&_button]:justify-center [&_button]:gap-1.5 [&_button]:rounded-ui-md [&_button]:border [&_button]:border-solid [&_button]:border-primary/25 [&_button]:bg-transparent [&_button]:px-3 [&_button]:py-2 [&_button]:text-inherit [&_button:disabled]:cursor-not-allowed" aria-label={trUi("common.ui.feedModeration")}>
      <div className="flex flex-wrap items-center gap-2.5 [&>button[aria-expanded]]:text-primary">
        <ShieldCheck size={20} className="text-primary" aria-hidden="true" />
        <strong>Kiểm duyệt nội dung</strong>
        <span className="text-[0.85rem] text-muted-foreground">{reports.length} báo cáo chờ xử lý</span>
        <button type="button" className="ml-auto overlay-compact:ml-0" onClick={() => setOpen((v) => !v)} aria-expanded={open}>
          {open ? trUi("common.collapse") : 'Xem báo cáo'}
        </button>
      </div>
      <PlaceReview request={request} onForbidden={() => setAllowed(false)} />
      {open && (
        <div className="grid gap-3 pt-3">
          <button type="button" className="justify-self-start" onClick={() => void load()} disabled={loading || busy !== null}>
            <RefreshCw size={16} aria-hidden="true" />{trUi("common.refresh")}</button>
          {error && <p role="alert" className="text-danger">{error}</p>}
          {!reports.length && !loading && <p>Không có báo cáo đang chờ xử lý.</p>}
          {reports.map((report) => (
            <article key={report.id} className="rounded-xl border border-border-subtle p-3 wrap-anywhere">
              <div><strong>{report.targetType === 'community' ? trUi('feed.community') : report.targetType === 'post' ? trUi("feed.post") : report.targetType === 'comment' ? trUi("feed.comment") : report.targetType === 'travel_entry' ? trUi('discover.hubNav') : report.targetType === 'travel_reply' ? trUi('discover.hubAnswer') : 'Story'} #{report.targetId}</strong>
                <small className="mt-1 block text-[0.8rem] text-muted-foreground"> Báo cáo bởi @{report.reporter} · {new Date(report.createdAt).toLocaleString('vi-VN')}</small>
              </div>
              <p className="my-2.5 whitespace-pre-wrap"><strong>Lý do:</strong> {report.reason}</p>
              <p className="my-2.5 whitespace-pre-wrap"><strong>Nội dung:</strong> {report.preview}</p>
              <div className="flex flex-wrap gap-2 [&>button:last-child]:border-danger/25 [&>button:last-child]:text-danger">
                <button type="button" disabled={busy !== null} onClick={() => void review(report, 'dismiss')}>
                  Bỏ qua
                </button>
                <button type="button" disabled={busy !== null} onClick={() => void review(report, 'remove')}>
                  {report.targetType === 'community' ? trUi('feed.boardDelist') : trUi('feed.boardRemove')}
                </button>
              </div>
            </article>
          ))}
          {hasMore && <button type="button" disabled={loading || busy !== null} onClick={() => void loadMore()}>
            Tải thêm báo cáo
          </button>}
        </div>
      )}
    </section>
  )
}