import type { useUiTranslation } from '@/shared/i18n/locale'
type BrowserGeoError = {
  code?: unknown
  message?: unknown
}

async function geolocationPermissionState(): Promise<PermissionState | 'unknown'> {
  if (!navigator.permissions?.query) return 'unknown'
  try {
    const status = await navigator.permissions.query({ name: 'geolocation' as PermissionName })
    return status.state
  } catch {
    return 'unknown'
  }
}

export { getCurrentPositionSmart } from '@/shared/lib/geolocation'

export async function geolocationErrorMessage(error: unknown, t: ReturnType<typeof useUiTranslation>) {
  if (!window.isSecureContext) return t('discover.gpsSecure')
  const code = (error as BrowserGeoError | null)?.code
  if (code === 1 || await geolocationPermissionState() === 'denied') return t('discover.gpsDenied')
  return t(code === 3 ? 'discover.gpsTimeout' : 'discover.geoOff')
}
