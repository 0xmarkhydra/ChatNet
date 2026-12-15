import { renderToStaticMarkup } from 'react-dom/server'
import { describe, expect, it } from 'vitest'
import type { Post } from '../../feed'
import ProfileTravelPlaces from './ProfileTravelPlaces'

const props = { busy: false, more: false, error: '', onMore() {}, onOpen() {}, onRetry() {} }
function markup(content: string) {
  // A published post can carry both a device location and the destination selected by its author.
  const post = { id: 7, visibility: 'public', content,
    publishLocation: { latitude: 21, longitude: 105, accuracy: 10, placeName: 'Device location' } } as Post
  return renderToStaticMarkup(<ProfileTravelPlaces {...props} posts={[post]} />)
}

describe('profile travel footprint', () => {
  it('plots the explicit destination and keeps the device location out of the footprint', () => {
    const html = markup('📍 Hội An [map:15.88,108.33]\nA winter visit')
    expect(html).toContain('<title>Hội An</title>')
    expect(html).toContain('Hội An')
    expect(html).not.toContain('Device location')
  })

  it('keeps repeated check-ins as posts but plots each coordinate only once', () => {
    const posts = [7, 8].map(id => ({ id, visibility: 'public', content: '📍 Hội An [map:15.88,108.33]\nA visit' } as Post))
    const html = renderToStaticMarkup(<ProfileTravelPlaces {...props} posts={posts} />)
    expect(html.match(/<title>Hội An<\/title>/g)).toHaveLength(1)
    expect(html.match(/<li(?: | >|>)/g)).toHaveLength(2)
  })

  it('restricts visitor travel check-ins to original public posts', () => {
    const posts = [
      { id: 1, visibility: 'public', content: '📍 Public destination' },
      { id: 2, visibility: 'friends', content: '📍 Friends destination' },
      { id: 3, visibility: 'private', content: '📍 Private destination' },
      { id: 4, content: '📍 Unknown visibility' },
      { id: 5, visibility: 'public', repostKind: 'quote', content: '📍 Reposted destination' },
      { id: 6, visibility: 'public', communityId: 9, content: '📍 Community destination' },
    ] as Post[]
    const html = renderToStaticMarkup(<ProfileTravelPlaces {...props} publicOnly showMap={false} posts={posts} />)
    expect(html).toContain('Public destination')
    for (const label of ['Friends destination', 'Private destination', 'Unknown visibility', 'Reposted destination', 'Community destination']) expect(html).not.toContain(label)
    const own = renderToStaticMarkup(<ProfileTravelPlaces {...props} showMap={false} posts={posts} />)
    expect(own).toContain('Private destination')
    expect(own).not.toContain('Reposted destination')
    expect(own).not.toContain('Community destination')
  })

  it('reserves the map space during loading and does not show an empty message', () => {
    const html = renderToStaticMarkup(<ProfileTravelPlaces {...props} busy posts={[]} />)
    expect(html).toContain('aspect-[2.2]')
    expect(html).toContain('aria-busy="true"')
    expect(html).not.toContain('Chưa có check-in')
  })

  it('retains a text check-in without inventing a coordinate', () => {
    const html = markup('📍 Hội An\nA winter visit')
    expect(html).toContain('Hội An')
    expect(html).not.toContain('<title>Hội An</title>')
  })
})