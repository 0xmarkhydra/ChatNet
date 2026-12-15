import { useUiTranslation } from '@/shared/i18n/locale'
import { useState } from 'react'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogTitle } from '@/shared/ui/dialog'
import { Art, field } from './parts'
import sample from './sample.json'
export type EditorKind = { type: 'note' | 'media' | 'trip' | 'check'; index?: number; place?: number }
type Note = (typeof sample.notes)[number]
type Trip = (typeof sample.trips)[number]
type Album = (typeof sample.albums)[number] & { video?: boolean }
export function Editor({
  kind,
  close,
  trip,
  note,
  saveTrip,
  saveNote,
  saveMedia,
}: {
  kind: EditorKind
  close: () => void
  trip?: Trip
  note?: Note
  saveTrip: (t: Trip) => void
  saveNote: (n: Note) => void
  saveMedia: (a: Album) => void
}) {
  const t = useUiTranslation()
  const type = kind.type,
    isTrip = type === 'trip',
    isNote = type === 'note'
  const [pic, setPic] = useState(trip?.pic ?? note?.pic ?? ''),
    [video, setVideo] = useState(false),
    [loading, setLoading] = useState(false)
  const [place, setPlace] = useState(kind.place ?? note?.place ?? 0),
    [start, setStart] = useState(trip?.start ?? note?.date ?? new Date().toISOString().slice(0, 10))
  const title = {
    note: t('profile.travelWrite'),
    media: t('profile.previewAddMemory'),
    check: t('profile.travelCheckIn'),
    trip: trip ? t('profile.previewEditItinerary') : t('profile.previewCreateTrip'),
  }[type]
  return (
    <Dialog
      open
      onOpenChange={(v) => {
        if (!v) close()
      }}
    >
      <DialogContent aria-describedby={undefined}>
        <DialogTitle>{title}</DialogTitle>
        <form
          className="grid gap-3"
          onSubmit={(e) => {
            e.preventDefault()
            const values = new FormData(e.currentTarget)
            const name = String(values.get('name')).trim() || sample.locs[place],
              body = String(values.get('body') ?? '')
            if (isTrip) {
              const end = String(values.get('end'))
              const count = Math.floor((Date.parse(end) - Date.parse(start)) / 86400000) + 1
              const lines = body.split('\n')
              saveTrip({
                name,
                pic: pic || sample.pictures[place],
                who: trip?.who ?? [],
                start,
                end,
                days: Array.from(
                  { length: count },
                  (_, i) =>
                    lines[i]
                      ?.split(';')
                      .map((v) => v.trim())
                      .filter(Boolean) ?? [],
                ),
              })
            } else if (isNote) saveNote({ name, place, pic: pic || sample.pictures[place], date: start, body })
            else saveMedia({ name, place, pic, video })
          }}
        >
          <input
            className={field}
            name="name"
            placeholder={t('profile.travelTitle')}
            defaultValue={trip?.name ?? note?.name}
            required={isNote || isTrip}
          />
          <select
            className={field}
            aria-label={t('profile.travelPlaces')}
            value={place}
            onChange={(e) => setPlace(+e.target.value)}
          >
            {sample.locs.map((label, i) => (
              <option key={i} value={i}>
                {label}
              </option>
            ))}
          </select>
          {(isTrip || isNote) && (
            <input
              className={field}
              type="date"
              aria-label={t('profile.previewDay')}
              required
              value={start}
              onChange={(e) => setStart(e.target.value)}
            />
          )}
          {isTrip && (
            <input
              className={field}
              type="date"
              aria-label={t('profile.previewEndDate')}
              required
              min={start}
              max={start ? new Date(Date.parse(start) + 365 * 86400000).toISOString().slice(0, 10) : undefined}
              defaultValue={trip?.end ?? start}
              name="end"
            />
          )}
          {(isTrip || isNote) && (
            <textarea
              name="body"
              className={field}
              rows={5}
              required
              placeholder={isTrip ? t('profile.previewOneDayPerLine') : t('profile.previewCaptureYourMoment')}
              defaultValue={trip?.days.map((d) => d.join('; ')).join('\n') ?? note?.body}
            />
          )}
          {pic && !video && <Art pic={pic} className="h-32 w-full rounded-xl object-cover" />}
          <input
            type="file"
            aria-label={t('profile.travelFilterPhotos')}
            accept={type === 'media' ? 'image/*,video/*' : 'image/*'}
            onChange={(e) => {
              const file = e.target.files?.[0]
              if (!file) return
              const reader = new FileReader()
              setLoading(true)
              reader.onloadend = () => {
                setVideo(file.type.startsWith('video'))
                setPic(String(reader.result ?? ''))
                setLoading(false)
              }
              reader.readAsDataURL(file)
            }}
          />
          <small className="text-muted-foreground">{t('profile.previewSampleDataResetsOn')}</small>
          <Button type="submit" disabled={loading || (!pic && type === 'media')}>
            {t('profile.previewSavePreview')}
          </Button>
        </form>
      </DialogContent>
    </Dialog>
  )
}
