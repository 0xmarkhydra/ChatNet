import { describe, expect, it } from 'vitest'
import { contactCardUrl, contactCardUsername } from './contactCardLink'

const origin = 'https://chat.example.test'

describe('contact card link', () => {
  it('round-trips a username', () => {
    expect(contactCardUrl(origin, 'alice.b')).toBe('https://chat.example.test/?connect=alice.b')
    expect(contactCardUsername(contactCardUrl(origin, 'alice.b'), origin)).toBe('alice.b')
    expect(contactCardUsername('  https://chat.example.test/?connect=alice  ', origin)).toBe('alice')
  })

  it('rejects anything that is not exactly one connect link of this site', () => {
    for (const text of [
      'hello https://chat.example.test/?connect=alice',
      'https://other.example.test/?connect=alice',
      'https://chat.example.test/?connect=alice&x=1',
      'https://chat.example.test/?connect=alice&connect=bob',
      'https://chat.example.test/?connect=a',
      'https://chat.example.test/?connect=-alice',
      'https://chat.example.test/?connect=alice#frag',
      'https://chat.example.test/post/1',
      'connect=alice',
      '',
    ]) expect(contactCardUsername(text, origin), text).toBeNull()
  })
})
