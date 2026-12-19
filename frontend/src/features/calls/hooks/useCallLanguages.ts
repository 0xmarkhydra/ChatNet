import { useCallback, useEffect, useMemo, useState, type SetStateAction } from 'react'
import { buildLanguageOptions } from '../../i18n'
import type { CallRequest } from '../lib/calls'
import { useLatest } from '../../../shared/hooks/useLatest'

function languageAlias(value: string) {
  const base = value.toLowerCase().split('-')[0]
  return base === 'zh' ? 'zh-Hans' : base === 'pt' ? 'pt-BR' : base === 'tl' ? 'fil' : base
}

function supportedCode(languages: string[], requested: string) {
  const code = requested.toLowerCase()
  return languages.find(language => language.toLowerCase() === code)
}

type LanguageSelection = { value: string; preference?: { code: string; persisted: boolean } }

export function useCallLanguages(request: CallRequest, sourceLanguage: string, targetLanguage: string) {
  const [selection, setSelection] = useState<LanguageSelection>(() => {
    const stored = localStorage.getItem('chatnet.call.target-language.v1')
    const code = stored || targetLanguage
    return { value: languageAlias(code), preference: { code, persisted: Boolean(stored) } }
  })
  const setCallTargetLanguage = useCallback((next: SetStateAction<string>) => {
    setSelection(current => ({
      value: typeof next === 'function' ? next(current.value) : next,
    }))
  }, [])
  const [availableLanguages, setAvailableLanguages] = useState<string[]>([])
  const targetLanguageRef = useLatest(targetLanguage)
  useEffect(() => {
    let mounted = true
    request('/api/calls/translation/languages').then(async (response) => {
      if (!response.ok) return
      const body = await response.json() as { languages?: string[] }
      const languages = body.languages
      if (mounted && Array.isArray(languages)) {
        setAvailableLanguages(languages)
        setSelection(current => {
          const latest = targetLanguageRef.current
          // A saved choice may outlive a settings change; an initial default may not.
          const preference = current.preference
          const stale = Boolean(preference && !preference.persisted && preference.code.toLowerCase() !== latest.toLowerCase())
          const initialExact = preference && !stale ? supportedCode(languages, preference.code) : undefined
          // A stale initial default must not win through its alias either.
          const value = initialExact ||
            (stale ? undefined : supportedCode(languages, current.value)) ||
            supportedCode(languages, latest) ||
            supportedCode(languages, languageAlias(latest)) ||
            supportedCode(languages, latest.split('-')[0]) || 'en'
          return { value }
        })
      }
    }).catch(() => undefined)
    return () => { mounted = false }
  }, [request, targetLanguageRef])

  const languageOptions = useMemo(() => {
    const catalog = buildLanguageOptions(sourceLanguage)
    return availableLanguages.map((value) => {
      const option = catalog.find((item) => item.code === value.split('-')[0])
      const fallback = new Intl.DisplayNames([sourceLanguage], { type: 'language' }).of(value) || value
      return { value, label: (option?.flag || '🌐') + ' ' + (option?.localizedLanguage || fallback) +
        (value.includes('-') ? ' (' + value + ')' : '') + ' · ' + (option?.nativeLanguage || value) }
    }).sort((a,b) => a.label.localeCompare(b.label, sourceLanguage))
  }, [sourceLanguage, availableLanguages])

  return { callTargetLanguage: selection.value, setCallTargetLanguage, languageOptions }
}
