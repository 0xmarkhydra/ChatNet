// @vitest-environment jsdom
import { expect, it } from 'vitest'
import { applyLiveFragment, type LiveSegment } from './ambientLive'

it('updates both language directions independently and incrementally', () => {
  let segments: LiveSegment[] = []
  const open = new Map<string, number>()
  let id = 0
  const update = (type: 'original' | 'translated' | 'boundary', source: string, target: string, text = '', finished = false) => {
    segments = applyLiveFragment(segments, { type, source, target, text, finished }, open, () => ++id, 'vi')
  }
  update('original','vi','en','Xin')
  update('translated','vi','en','Hello')
  update('original','en','vi','How are you?')
  update('translated','en','vi','Bạn khỏe')
  update('original','vi','en',' chào')
  update('translated','en','vi',' không?',true)
  expect(segments).toEqual([
    {id:1, source:'vi',target:'en',side:'self',attribution:'language',original:'Xin chào',translation:'Hello'},
    {id:2, source:'en',target:'vi',side:'other',attribution:'language',original:'How are you?',translation:'Bạn khỏe không?'},
  ])
  update('boundary','vi','en')
  update('original','vi','en','Cảm ơn')
  expect(segments[2].id).toBe(3)
})