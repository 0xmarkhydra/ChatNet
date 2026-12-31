// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { expect, it, vi } from 'vitest'
import type { UIMessageKey } from '../../i18n'
import ProfileMessageSoundSettings from './ProfileMessageSoundSettings'

it.each([
  { compact: false, enabled: false, label: 'profile.messageSound' },
  { compact: false, enabled: true, label: 'profile.messageSound' },
  { compact: true, enabled: false, label: 'profile.soundOn' },
  { compact: true, enabled: true, label: 'profile.soundOff' },
])('preserves the sound controls (compact=$compact, enabled=$enabled)', async ({ compact, enabled, label }) => {
  vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
  const host = document.createElement('div')
  document.body.append(host)
  const root = createRoot(host)
  const onToggle = vi.fn()
  const onPreview = vi.fn(async () => undefined)
  const render = (t: (key: UIMessageKey) => string) => act(() => root.render(
    <ProfileMessageSoundSettings t={t} enabled={enabled} onToggle={onToggle} onPreview={onPreview} compact={compact} />
  ))

  try {
    render(key => key)
    const toggle = host.querySelector<HTMLButtonElement>('button[role="switch"]')!
    expect(toggle.getAttribute('aria-checked')).toBe(String(enabled))
    expect(toggle.getAttribute('aria-label')).toBe(label)
    expect(toggle.classList.contains('on')).toBe(enabled)
    expect(host.querySelectorAll('.message-sound-row')).toHaveLength(1)
    expect(host.textContent).toContain('profile.messageSoundHint')
    expect(onToggle).not.toHaveBeenCalled()
    expect(onPreview).not.toHaveBeenCalled()
    act(() => toggle.click())
    expect(onToggle).toHaveBeenCalledTimes(1)
    expect(onPreview).not.toHaveBeenCalled()

    const preview = host.querySelector<HTMLButtonElement>('.message-sound-preview-button')
    if (enabled) {
      expect(preview?.textContent?.trim()).toBe('profile.soundPreview')
      expect(preview?.getAttribute('aria-label')).toBe(compact ? 'profile.soundPreview' : null)
      await act(async () => preview!.click())
      expect(onPreview).toHaveBeenCalledTimes(1)
      expect(onToggle).toHaveBeenCalledTimes(1)
    } else {
      expect(preview).toBeNull()
      expect(host.querySelector('.message-sound-preview-row')).toBeNull()
    }

    render(key => 'localized:' + key)
    expect(toggle.getAttribute('aria-label')).toBe('localized:' + label)
    expect(host.textContent).toContain('localized:profile.messageSoundHint')
    expect(onToggle).toHaveBeenCalledTimes(1)
    expect(onPreview).toHaveBeenCalledTimes(enabled ? 1 : 0)
  } finally {
    act(() => root.unmount())
    host.remove()
    vi.unstubAllGlobals()
  }
})
