// Shared wire format for in-call and ambient interpretation.
export const translatedSampleRate = 24000
export function decodeTranslatedPCM(data: string): Uint8Array | null {
  if (!data || data.length > 350_000) return null
  try {
    const binary = atob(data)
    if (!binary.length || binary.length % 2 || binary.length > 256 * 1024) return null
    return Uint8Array.from(binary, char => char.charCodeAt(0))
  } catch { return null }
}
