/** Localised "12 Dec – 17 Dec 2026"; empty when the dates are missing or invalid. */
export function formatTripDates({ startDate, endDate }: { startDate: string; endDate: string }, locale: string): string {
  const start = Date.parse(startDate + 'T00:00:00Z'), end = Date.parse(endDate + 'T00:00:00Z')
  if (!Number.isFinite(start) || !Number.isFinite(end) || end < start) return ''
  try {
    return new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeZone: 'UTC' }).formatRange(start, end)
  } catch {
    return ''
  }
}
