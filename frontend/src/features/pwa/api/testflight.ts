import { API } from '@/shared/lib/config'

export async function inviteTester(email: string) {
  const response = await fetch(`${API}/api/auth/testflight`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email }),
    signal: AbortSignal.timeout(12000),
    redirect: 'error',
  })
  switch (response.status) {
    case 204: return 'accepted'
    case 400: return 'invalid'
    case 429: return 'limited'
    default: return 'unavailable'
  }
}
