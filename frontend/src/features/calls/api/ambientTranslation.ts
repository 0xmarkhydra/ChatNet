import type { CallRequest } from '../lib/calls'

export async function translateAmbient(request: CallRequest, text: string, target: string, signal: AbortSignal): Promise<string> {
  const response = await request('/api/translate', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ text, target }), signal,
  })
  const result = await response.json().catch(() => null) as { translatedText?: unknown } | null
  if (!response.ok || typeof result?.translatedText !== 'string' || !result.translatedText.trim()) {
    throw new Error('Translation failed')
  }
  return result.translatedText
}
