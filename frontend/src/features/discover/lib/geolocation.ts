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

function getPosition(options: PositionOptions) {
  return new Promise<GeolocationPosition>((resolve, reject) => {
    navigator.geolocation.getCurrentPosition(resolve, reject, options)
  })
}

export async function getCurrentPositionSmart(): Promise<GeolocationPosition> {
  if (!window.isSecureContext) {
    throw new Error('ChatNet cần HTTPS để dùng vị trí.')
  }
  if (!navigator.geolocation) {
    throw new Error('Trình duyệt không hỗ trợ định vị.')
  }

  const permission = await geolocationPermissionState()
  if (permission === 'denied') {
    const error = new Error('Browser geolocation permission is denied') as Error & { code?: number }
    error.code = 1
    throw error
  }

  try {
    return await getPosition({
      enableHighAccuracy: true,
      timeout: 15000,
      maximumAge: 30000,
    })
  } catch (error) {
    const code = Number((error as BrowserGeoError | null)?.code || 0)
    if (code !== 2 && code !== 3) throw error

    // A Mac can fail high-accuracy positioning even while Location Services is enabled.
    // Retry once with a cached/network-assisted position before surfacing an error.
    return getPosition({
      enableHighAccuracy: false,
      timeout: 10000,
      maximumAge: 5 * 60 * 1000,
    })
  }
}

export async function geolocationErrorMessage(error: unknown, t: ReturnType<typeof useUiTranslation>) {
  if (!window.isSecureContext) return t('discover.gpsSecure')
  const code = (error as BrowserGeoError | null)?.code
  if (code === 1 || await geolocationPermissionState() === 'denied') return t('discover.gpsDenied')
  return t(code === 3 ? 'discover.gpsTimeout' : 'discover.geoOff')
}
