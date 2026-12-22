const backgrounds: Record<string, string> = {
  none: 'bg-surface-page text-muted-foreground',
  violet: 'bg-violet bg-transparent bg-linear-[130deg] from-post-violet-from to-post-violet-to text-card',
  blue: 'bg-blue bg-transparent bg-linear-[135deg] from-post-blue-from to-post-blue-to text-card',
  sunset: 'bg-sunset bg-transparent bg-linear-[135deg] from-post-sunset-from to-post-sunset-to text-card',
  mint: 'bg-mint bg-transparent bg-linear-[135deg] from-post-mint-from to-post-mint-to text-card',
  night: 'bg-night bg-transparent bg-linear-[135deg] from-post-night-from to-post-night-to text-card',
}

export const postBackgroundClass = (name: string): string => backgrounds[name] ?? ''
