// @vitest-environment jsdom
import { act, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { describe, expect, it, vi } from 'vitest'
import { createUiTranslator, formatUiDate, formatUiNumber, formatUiRelativeTime, translateSystemNotice, UiLocaleContext, useUiTranslation } from './locale'

describe('shared i18n', () => {
  it('formats elapsed time in the selected locale and handles old or invalid dates', () => {
    const now = Date.parse('2026-11-27T09:00:00Z')
    expect(formatUiRelativeTime('2026-11-27T08:59:30Z', 'en', 'Just now', now)).toBe('Just now')
    expect(formatUiRelativeTime('2026-11-27T08:59:00Z', 'en', 'Just now', now)).toBe('1 minute ago')
    expect(formatUiRelativeTime('2026-11-26T09:00:00Z', 'en', 'Just now', now)).toBe('1 day ago')
    expect(formatUiRelativeTime('2026-11-01T00:00:00Z', 'en', 'Just now', now)).toBe(formatUiDate('2026-11-01T00:00:00Z', 'en', {year:'numeric',month:'numeric',day:'numeric'}))
    expect(formatUiRelativeTime('invalid', 'en', 'Just now', now)).toBe('')
  })

  it('formats counts and dates for the selected locale', () => {
    expect(createUiTranslator('en')('common.countMembers', { count: 1 })).toBe('1 member')
    expect(createUiTranslator('en')('common.countMembers', { count: 1200 })).toBe('1,200 members')
    expect(createUiTranslator('vi')('common.countMembers', { count: 1200 })).toBe('1.200 thành viên')
    expect(formatUiNumber(1234.5, 'en')).toBe('1,234.5')
    expect(formatUiDate('2026-11-27T10:00:00Z', 'en', { month: 'long', timeZone: 'UTC' })).toBe('November')
    expect(formatUiDate('invalid', 'vi', { day: 'numeric' })).toBe('')
    expect(createUiTranslator('ja', { 'copy.chat.messages': 'メッセージ' })('chat.messages')).toBe('メッセージ')
  })

  it('translates shared dynamic notices without modifying names or unknown details', () => {
    const t = createUiTranslator('en')
    expect(translateSystemNotice('Đã gửi bài viết đến Gia đình.', t)).toBe('Post sent to Gia đình.')
    expect(translateSystemNotice('Đã gửi thông báo test tới 2 thiết bị.', t)).toBe('Test notification sent to 2 devices.')
    expect(translateSystemNotice('Không khởi tạo được Push Notification: lỗi thiết bị', t)).toBe('Could not initialize push notifications: lỗi thiết bị')
    expect(translateSystemNotice('Nội dung người dùng', t)).toBe('Nội dung người dùng')
  })

  it('changes text across components without remounting or translating user content', async () => {
    vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
    const host = document.createElement('div')
    const root = createRoot(host)
    function Child() {
      const t = useUiTranslation()
      const [draft, setDraft] = useState('Tin nhắn do người dùng nhập')
      return <><button aria-label={t('chat.messages')} onClick={() => setDraft('Nội dung mới')}>{t('chat.messages')}</button><p>{draft}</p><span>{t('feed.post')}</span></>
    }
    function render(locale: string) {
      return <UiLocaleContext.Provider value={{ locale }}><Child /></UiLocaleContext.Provider>
    }
    try {
      await act(async () => root.render(render('vi')))
      expect(host.querySelector('button')?.textContent).toBe('Tin nhắn')
      await act(async () => host.querySelector('button')?.click())
      await act(async () => root.render(render('en')))
      expect(host.querySelector('button')?.textContent).toBe('Messages')
      expect(host.querySelector('button')?.getAttribute('aria-label')).toBe('Messages')
      expect(host.querySelector('span')?.textContent).toBe('Post')
      expect(host.querySelector('p')?.textContent).toBe('Nội dung mới')
      await act(async () => root.render(render('vi')))
      expect(host.querySelector('button')?.textContent).toBe('Tin nhắn')
    } finally { await act(async () => root.unmount()); vi.unstubAllGlobals() }
  })
})

describe('translator formatter reuse', () => {
  it.each(['vi', 'en', 'zh', 'ja', 'ko'])('preserves localized numeric copy and plural variants for %s', locale => {
    const translator = createUiTranslator(locale.toUpperCase() + '-XX', {
      'copy.common.countMembers': 'other: {count}, {n}, {missing}',
      'copy.common.countMembers.one': 'one: {count}, {n}, {missing}',
    })
    const numeric = new Intl.NumberFormat(locale)
    const plural = new Intl.PluralRules(locale)
    for (const count of [0, 1, 2, 1200]) {
      const variant = plural.select(count) === 'one' ? 'one' : 'other'
      expect(translator('common.countMembers', { count, n: -1234.5 })).toBe(
        variant + ': ' + numeric.format(count) + ', ' + numeric.format(-1234.5) + ', {missing}',
      )
    }
  })

  it('allocates lazily and reuses formatters only inside the translator', () => {
    const NumberFormat = Intl.NumberFormat
    const PluralRules = Intl.PluralRules
    const numbers = vi.spyOn(Intl, 'NumberFormat').mockImplementation(function (...args: ConstructorParameters<typeof NumberFormat>) {
      return new NumberFormat(...args)
    })
    const plurals = vi.spyOn(Intl, 'PluralRules').mockImplementation(function (...args: ConstructorParameters<typeof PluralRules>) {
      return new PluralRules(...args)
    })
    try {
      const translator = createUiTranslator('en', { 'copy.chat.messages': '{value} {missing}' })
      expect(Reflect.apply(translator, null, ['chat.messages', null])).toBe('{value} {missing}')
      expect(Reflect.apply(translator, null, ['chat.messages', { value: null }])).toBe('null {missing}')
      expect(numbers).not.toHaveBeenCalled()
      expect(plurals).not.toHaveBeenCalled()
      expect(translator('chat.messages', { value: 5 })).toBe('5 {missing}')
      expect(plurals).not.toHaveBeenCalled()
      expect(translator('common.countMembers', { count: 1 })).toBe('1 member')
      expect(translator('common.countMembers', { count: 5 })).toBe('5 members')
      expect(numbers).toHaveBeenCalledTimes(1)
      expect(plurals).toHaveBeenCalledTimes(1)
      expect(createUiTranslator('en')('common.countMembers', { count: 2 })).toBe('2 members')
      expect(numbers).toHaveBeenCalledTimes(2)
      expect(plurals).toHaveBeenCalledTimes(2)
    } finally {
      numbers.mockRestore()
      plurals.mockRestore()
    }
  })

  it('preserves fallback copy and refreshes numeric locale for a saved auto locale', () => {
    const languages = vi.spyOn(navigator, 'languages', 'get').mockReturnValue(['en-US'])
    try {
      const translator = createUiTranslator('auto')
      expect(translator('common.countMembers', { count: 1200 })).toBe('1,200 members')
      languages.mockReturnValue(['vi-VN'])
      expect(translator('common.countMembers', { count: 1200 })).toBe('1.200 members')
      expect(createUiTranslator('unsupported')('common.countMembers', { count: 1200 }))
        .toBe(createUiTranslator('vi')('common.countMembers', { count: 1200 }))
    } finally {
      languages.mockRestore()
    }
  })
})
