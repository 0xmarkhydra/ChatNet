import { BookOpen, Camera, Castle, Coffee, Crown, Drum, Earth, Flag, Flame, Lamp, Landmark, Leaf, Mountain, MountainSnow, PartyPopper, Route, Sandwich, ShoppingBasket, Soup, Sprout, Store, Sun, Sunrise, Tent, TowerControl, TrainFront, Turtle, Users, Waves, Waypoints, type LucideIcon } from 'lucide-react'
import JourneyBadgeArt, { type BadgeShape } from './JourneyBadgeArt'
import type { TravelBadgeCode } from '../utils/travelBadgeLevels'

const styles: Record<TravelBadgeCode, [LucideIcon, BadgeShape, string]> = {
  halong: [Waves, 'arch', 'text-sky-700'], terrace: [Sprout, 'flower', 'text-lime-700'], lungcu: [Flag, 'pennant', 'text-red-700'],
  turtle: [Turtle, 'squircle', 'text-teal-700'], hue: [Crown, 'shield', 'text-violet-700'], hoian: [Lamp, 'arch', 'text-orange-700'],
  dragon: [Flame, 'burst', 'text-rose-700'], cham: [Landmark, 'octa', 'text-amber-700'], cave: [Mountain, 'hex', 'text-slate-700'],
  benthanh: [Store, 'ticket', 'text-blue-700'], market: [ShoppingBasket, 'stamp', 'text-emerald-700'], pho: [Soup, 'rosette', 'text-orange-700'],
  coffee: [Coffee, 'squircle', 'text-amber-800'], nonla: [Sun, 'flower', 'text-yellow-700'], drum: [Drum, 'burst', 'text-amber-700'],
  banhmi: [Sandwich, 'stamp', 'text-yellow-700'], tet: [PartyPopper, 'flower', 'text-pink-700'], train: [TrainFront, 'ticket', 'text-indigo-700'],
  pass: [Route, 'hex', 'text-teal-700'], lighthouse: [TowerControl, 'shield', 'text-cyan-700'], peak: [MountainSnow, 'pennant', 'text-blue-700'],
  sunrise: [Sunrise, 'arch', 'text-orange-700'], camp: [Tent, 'hex', 'text-green-700'], asean: [Earth, 'octa', 'text-violet-700'],
  silk: [Waypoints, 'rosette', 'text-fuchsia-700'], europe: [Castle, 'shield', 'text-indigo-700'], story: [BookOpen, 'pennant', 'text-lime-700'],
  moment: [Camera, 'squircle', 'text-cyan-700'], friends: [Users, 'stamp', 'text-rose-700'], green: [Leaf, 'flower', 'text-green-700'],
}

/** Level 0 is locked. */
export default function TravelBadgeArt({ code, level, className }: { code: TravelBadgeCode; level: number; className?: string }) {
  const [Icon, shape, tint] = styles[code]
  return <JourneyBadgeArt Icon={Icon} shape={shape} tint={tint} tier={level} earned={level > 0} code={code} className={className}/>
}
