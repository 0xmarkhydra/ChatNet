import type { MediaAttachment } from './media'

export function formatTime(value?: string, locale = 'vi-VN') {
  if (!value) return ''
  return new Date(value).toLocaleTimeString(locale, { hour: '2-digit', minute: '2-digit' })
}

/** Compact inbox timestamp based on local calendar days, not elapsed hours. */
export function formatConversationTime(value?: string, locale = 'vi', now = new Date()) {
  if (!value) return ''
  const date = new Date(value)
  if (!Number.isFinite(date.getTime())) return ''
  const calendarDay = (d: Date) => Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000
  const age = calendarDay(now) - calendarDay(date)
  const language = locale.toLowerCase().split(/[-_]/)[0]
  if (age === 0) return new Intl.DateTimeFormat(locale, { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(date)
  if (age > 0 && age < 7) {
    if (language === 'vi') return ['CN', 'Th 2', 'Th 3', 'Th 4', 'Th 5', 'Th 6', 'Th 7'][date.getDay()]
    if (language === 'zh') return '周' + '日一二三四五六'[date.getDay()]
    return new Intl.DateTimeFormat(locale, { weekday: 'short' }).format(date)
  }
  const year = date.getFullYear() !== now.getFullYear()
  if (language === 'vi') return `${date.getDate()} thg ${date.getMonth() + 1}${year ? `, ${date.getFullYear()}` : ''}`
  return new Intl.DateTimeFormat(language === 'en' ? 'en-GB' : locale, {
    day: 'numeric', month: 'short', ...(year ? { year: 'numeric' } : {}),
  }).format(date)
}

export function formatBytes(value: number) {
  if (!Number.isFinite(value) || value <= 0) return ''
  if (value < 1024 * 1024) return `${Math.max(1, Math.round(value / 1024))} KB`
  return `${(value / 1024 / 1024).toFixed(value >= 10 * 1024 * 1024 ? 0 : 1)} MB`
}

export function attachmentLabel(items?: MediaAttachment[]) {
  const first = items?.[0]
  if (!first) return ''
  if (first.kind === 'image') return '[Ảnh]'
  if (first.kind === 'video') return '[Video]'
  if (first.kind === 'audio') return '[Âm thanh]'
  return '[Tệp]'
}
