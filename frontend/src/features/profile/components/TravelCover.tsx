import { ImageIcon } from 'lucide-react'
import { cn } from '@/shared/lib/utils'

export default function TravelCover({ className = '' }: { destination?: string; className?: string }) {
  return <div aria-hidden="true" className={cn('grid place-items-center bg-muted text-muted-foreground/50', className)}>
    <ImageIcon size={28} strokeWidth={1.5} />
  </div>
}
