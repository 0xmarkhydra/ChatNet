import { useState } from 'react'
import { Check, Palette } from 'lucide-react'
import { useUiTranslation } from '@/shared/i18n/locale'
import { cn } from '@/shared/lib/utils'
import { Button } from '@/shared/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogTitle, DialogTrigger } from '@/shared/ui/dialog'
import { PASSPORT_DESIGNS, PASSPORT_REGIONS, type PassportDesign, type PassportRegion } from '../utils/passportDesigns'

const REGION_KEYS = { all: 'common.all', north: 'profile.passportNorth', central: 'profile.passportCentral', south: 'profile.passportSouth' } as const

function DesignCard({ name, detail, code, image, accent, selected, onSelect }: {
  name: string; detail: string; code: string; image?: string; accent?: string; selected: boolean; onSelect: () => void
}) {
  return <button type="button" aria-pressed={selected} onClick={onSelect}
    className={cn('relative h-28 min-w-0 cursor-pointer overflow-hidden rounded-ui-lg border-2 border-solid bg-blue-800 bg-clip-padding p-0 text-start text-white focus-visible:outline-3 focus-visible:outline-offset-2 focus-visible:outline-primary', selected ? 'border-primary' : 'border-transparent')}>
    {image && <img src={image} alt="" loading="lazy" className="absolute inset-0 size-full object-cover" />}
    <span className="absolute inset-0 bg-linear-to-b from-slate-950/10 to-slate-950/80" />
    <span style={{ color: accent }} className="absolute left-2 top-2 rounded-full bg-slate-950/50 px-2 text-ui-caption font-bold">{code}</span>
    {selected && <span className="absolute right-2 top-2 grid size-6 place-items-center rounded-full bg-primary text-primary-foreground"><Check size={14} /></span>}
    <span className="absolute inset-x-2.5 bottom-2 grid"><strong className="truncate text-ui-label">{name}</strong><span className="truncate text-ui-caption text-white/80">{detail}</span></span>
  </button>
}

/** Opens the list of passport designs. The choice shows on the book at once, so the list closes after it. */
export default function PassportDesignPicker({ design, onChange }: { design: PassportDesign | undefined; onChange: (id: string | null) => void }) {
  const t = useUiTranslation()
  const [open, setOpen] = useState(false)
  const [region, setRegion] = useState<'all' | PassportRegion>('all')
  const choose = (id: string | null) => {
    onChange(id)
    setOpen(false)
  }
  return <Dialog open={open} onOpenChange={setOpen}>
    <DialogTrigger asChild><Button variant="outline"><Palette />{t('profile.passportDesign')}</Button></DialogTrigger>
    <DialogContent className="flex max-h-[90dvh] max-w-2xl flex-col gap-3 p-5">
      <DialogTitle className="pe-7">{t('profile.passportDesign')}</DialogTitle>
      <DialogDescription className="m-0">{t('profile.passportDesignCount', { count: PASSPORT_DESIGNS.length })}</DialogDescription>
      <div className="flex flex-wrap gap-2">
        {(['all', ...PASSPORT_REGIONS] as const).map(option => <Button key={option} variant={option === region ? 'default' : 'outline'} aria-pressed={option === region} onClick={() => setRegion(option)}>{t(REGION_KEYS[option])}</Button>)}
      </div>
      <div className="grid min-h-0 grid-cols-2 gap-2.5 overflow-y-auto overscroll-contain p-1 sm:grid-cols-3">
        <DesignCard name={t('profile.passportDesignDefault')} detail={t('profile.travelCard')} code="VN" selected={!design} onSelect={() => choose(null)} />
        {PASSPORT_DESIGNS.filter(item => region === 'all' || item.region === region).map(item =>
          <DesignCard key={item.id} name={item.name} detail={item.landmark} code={item.code} image={item.image} accent={item.accent} selected={item.id === design?.id} onSelect={() => choose(item.id)} />)}
      </div>
    </DialogContent>
  </Dialog>
}
