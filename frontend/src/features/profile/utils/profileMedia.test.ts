import { describe, expect, it } from 'vitest'
import type { Post } from '../../feed'
import type { MediaAttachment } from '../../../shared/utils/media'
import { selectProfileMedia } from './profileMedia'

const attachment = (kind: MediaAttachment['kind'], url: string, storageRef: string): MediaAttachment =>
  ({ kind, url, storageRef, name: storageRef, sizeBytes: 20, contentType: 'application/octet-stream' })
const post = (id: number, attachments?: MediaAttachment[]): Post =>
  ({ id, author: 'aki', content: '', likes: 0, liked: false, comments: [], createdAt: '2026-01-01', attachments })

describe('selectProfileMedia', () => {
  it('preserves server order and original attachment indices for both galleries', () => {
    const photo = attachment('image', '/photo.jpg', 'same')
    const video = attachment('video', '/video.mp4', 'same')
    const posts = [post(2, [attachment('image', '', 'missing'), video, photo]), post(1, [photo]), post(3)]
    expect(selectProfileMedia(posts)).toEqual([
      { postId: 2, attachment: video, index: 1 },
      { postId: 2, attachment: photo, index: 2 },
      { postId: 1, attachment: photo, index: 0 },
    ])
    expect(selectProfileMedia(posts, 'image').map(({ postId, index }) => [postId, index])).toEqual([[2, 2], [1, 0]])
    expect(selectProfileMedia(posts, 'video')).toEqual([{ postId: 2, attachment: video, index: 1 }])
  })

  it('excludes blank URLs and returns empty results for an empty authorized timeline', () => {
    expect(selectProfileMedia([post(1, [attachment('image', '  ', 'blank')])])).toEqual([])
    expect(selectProfileMedia([])).toEqual([])
  })
})
