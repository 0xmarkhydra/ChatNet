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

export function useCallLanguages(request: CallRequest, sourceLanguage: string, targetLanguage: string) {
  const [selection, setSelection] = useState(() => {
    const preferred = localStorage.getItem('chatnet.call.target-language.v1') || targetLanguage
    return { value: languageAlias(preferred), preferred }
  })
  const setCallTargetLanguage = useCallback((next: SetStateAction<string>) => {
    setSelection(current => ({
      value: typeof next === 'function' ? next(current.value) : next,
      preferred: '',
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
          const value = (current.preferred && supportedCode(languages, current.preferred)) ||
            supportedCode(languages, current.value) ||
            supportedCode(languages, latest) ||
            supportedCode(languages, languageAlias(latest)) ||
            supportedCode(languages, latest.split('-')[0]) || 'en'
          return { value, preferred: '' }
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
