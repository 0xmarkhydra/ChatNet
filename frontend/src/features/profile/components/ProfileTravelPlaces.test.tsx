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