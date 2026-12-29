export async function inviteTester(email: string) {
  const response = await fetch('/api/auth/testflight', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email }),
    signal: AbortSignal.timeout(12000),
    redirect: 'error',
  })
  switch (response.status) {
    case 202:
    case 204: return 'accepted'
    case 400: return 'invalid'
    case 409: return 'unavailable'
    case 429: return 'limited'
    default: return 'unavailable'
  }
}
