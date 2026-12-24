import { useUiTranslation } from '@/shared/i18n/locale'
import boundaries from '../assets/travel-boundaries.json'

export type ProvinceComparison = { theirs: string[]; mine: string[] }

export default function ProfileProvinceMap({ theirs, mine, name }: ProvinceComparison & { name: string }) {
  const t = useUiTranslation()
  const groups = [
    { label: t('profile.compareBoth'), dot: 'bg-primary', fill: 'fill-primary', has: (code: string) => theirs.includes(code) && mine.includes(code) },
    { label: t('profile.compareOnly', { name }), dot: 'bg-(--soco-orange)', fill: 'fill-(--soco-orange)', has: (code: string) => theirs.includes(code) },
    { label: t('profile.compareOnlyYou'), dot: 'bg-foreground', fill: 'fill-foreground', has: (code: string) => mine.includes(code) },
  ]
  return <div className="bg-secondary p-3.5">
    <ul role="list" className="m-0 mb-ui-2 flex list-none flex-wrap gap-x-ui-4 gap-y-1.5 p-0 text-ui-label text-foreground">
      {groups.map(group => <li key={group.dot} className="flex items-center gap-ui-2"><span aria-hidden="true" className={'size-3 shrink-0 rounded-sm ' + group.dot} />{group.label}</li>)}
    </ul>
    <svg viewBox={boundaries.vietnamViewBox} role="img" aria-label={t('profile.compareMap', { name })} className="mx-auto block h-110 max-w-full">
      {boundaries.vietnam.map(({ code, path }) => <path key={code} d={path} fillRule="evenodd" vectorEffect="non-scaling-stroke" data-code={code}
        className={'stroke-secondary stroke-1 ' + (groups.find(group => group.has(code))?.fill ?? 'fill-primary/20')} />)}
    </svg>
    <p className="mt-ui-2 mb-0 text-ui-caption text-muted-foreground">{t('profile.travelMapApproximate')} <a href="https://data.humdata.org/dataset/cod-ab-vnm" target="_blank" rel="noreferrer" className="text-primary underline">GSO / OCHA HDX (CC BY-IGO)</a></p>
  </div>
}
