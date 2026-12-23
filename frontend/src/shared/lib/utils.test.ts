import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'
import { cn, fontSizeTokens } from './utils'

describe('cn with design tokens', () => {
  it('keeps a font-size token next to a text colour', () => {
    expect(cn('text-ui-body text-muted-foreground')).toBe('text-ui-body text-muted-foreground')
  })

  it('lets a later font-size token win', () => {
    expect(cn('text-ui-body', 'text-ui-caption')).toBe('text-ui-caption')
  })

  it('knows every font-size token declared in tailwind.css', () => {
    const css = readFileSync(new URL('../../styles/tailwind.css', import.meta.url), 'utf8')
    const declared = [...new Set([...css.matchAll(/--text-([a-z0-9-]+):/g)].map(match => match[1]))]
      .filter(name => !name.includes('--'))
      .sort()
    expect([...fontSizeTokens].sort()).toEqual(declared)
  })
})
