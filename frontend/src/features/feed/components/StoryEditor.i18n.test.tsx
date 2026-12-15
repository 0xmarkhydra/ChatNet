// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import { UiLocaleContext } from '@/shared/i18n/locale'
import StoryDraftExit from './StoryDraftExit'
import StoryMusicEditor from './StoryMusicEditor'

it('switches story labels in place while preserving the restored track', () => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const pause = vi.spyOn(HTMLMediaElement.prototype, 'pause').mockImplementation(() => {})
  const change = vi.fn()
  const host = document.createElement('div')
  const root = createRoot(host)
  const track = { title: 'Moon over Hà Nội', duration: 5, start: 2 }
  try {
    for (const [locale, prompt, remove] of [
      ['vi', 'Lưu bản nháp?', 'Bỏ nhạc'],
      ['en', 'Save draft?', 'Remove music'],
      ['zh', '保存草稿？', '移除音乐'],
      ['ja', '下書きを保存しますか？', '音楽を削除'],
      ['ko', '임시 저장할까요?', '음악 제거'],
    ]) {
      act(() => root.render(<UiLocaleContext.Provider value={{ locale }}>
        <StoryDraftExit onSave={async () => {}} onDiscard={() => {}} onCancel={() => {}} />
        <StoryMusicEditor disabled={false} active={false} saved={track} onChange={change} />
      </UiLocaleContext.Provider>))
      expect(host.querySelector('[role="alertdialog"]')?.getAttribute('aria-label')).toBe(prompt)
      expect(host.textContent).toContain(track.title)
      const button = host.querySelector<HTMLButtonElement>(`button[aria-label="${remove}"]`)
      expect(button).not.toBeNull()
      act(() => button!.click())
      expect(change).toHaveBeenLastCalledWith(null)
    }
  } finally { act(() => root.unmount()); pause.mockRestore(); vi.unstubAllGlobals() }
})
