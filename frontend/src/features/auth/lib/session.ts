import type { Session } from '../../../shared/types/session'

export type { Session }

function isRefreshCredential(value: unknown): value is string {
  return typeof value === 'string' && /^[A-Za-z0-9_-]{43}$/.test(value)
}

// This is a local format hint, not cryptographic verification. Only the
// existing refresh endpoint can establish a new authenticated access token.
function accessFormat(token: string, userId: number): { hasSid: boolean; sid: unknown } | null {
  const parts = token.split('.')
  if (parts.length !== 3 || !parts.every(part => /^[A-Za-z0-9_-]+$/.test(part)) || parts[2].length !== 43) return null
  const decode = (part: string) => JSON.parse(atob(part.replace(/-/g, '+').replace(/_/g, '/')))
  try {
    const header = decode(parts[0])
    const body = decode(parts[1])
    if (header?.alg !== 'HS256' || header.typ !== 'JWT' ||
      body?.uid !== userId || body.sub !== String(userId) ||
      typeof body.username !== 'string' || typeof body.displayName !== 'string' ||
      !Number.isSafeInteger(body.iat) || !Number.isSafeInteger(body.exp) || body.exp <= body.iat
    ) return null
    return { hasSid: Object.hasOwn(body, 'sid'), sid: body.sid }
  } catch {
    return null
  }
}

const sessionUUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i

export function parseSession(value: unknown): Session | null {
  if (!value || typeof value !== 'object') return null
  const candidate = value as Session
  if (
    typeof candidate.token !== 'string' || !candidate.token ||
    !Number.isSafeInteger(candidate.user?.id) || candidate.user.id <= 0 ||
    !['email', 'username', 'displayName'].every((key) => typeof candidate.user[key as keyof Session['user']] === 'string') ||
    (candidate.refreshToken !== undefined && !isRefreshCredential(candidate.refreshToken)) ||
    (candidate.sessionId !== undefined && (typeof candidate.sessionId !== 'string' || !candidate.sessionId))
  ) return null
  return { ...candidate, sessionId: candidate.sessionId || candidate.refreshToken || candidate.token }
}

export function loadSession(): Session | null {
  try {
    return parseSession(JSON.parse(localStorage.getItem('chatnet-session') || 'null'))
  } catch {
    return null
  }
}

function expiresSoon(token: string) {
  try {
    const encoded = token.split('.')[1].replace(/-/g, '+').replace(/_/g, '/')
    const { exp } = JSON.parse(atob(encoded))
    return typeof exp !== 'number' || exp * 1000 <= Date.now() + 5 * 60_000
  } catch {
    return true
  }
}

export function createSessionClient(baseURL: string, state: {
  get: () => Session | null
  save: (session: Session) => void
  expire: () => void
}, nativeAuth?: { refresh: (sessionId: string) => Promise<Session | null> }) {
  let pending: { from: Session; promise: Promise<Session | null> } | undefined
  let checking: { from: Session; promise: Promise<boolean> } | undefined
  const inspected = new WeakMap<Session, boolean>()
  const needsLegacyUpgrade = (session: Session) => {
    if (nativeAuth || !isRefreshCredential(session.refreshToken)) return false
    const cached = inspected.get(session)
    if (cached !== undefined) return cached
    const legacy = accessFormat(session.token, session.user.id)?.hasSid === false
    inspected.set(session, legacy)
    return legacy
  }
  const unchanged = (previous: Session) => {
    const current = state.get()
    return current?.sessionId === previous.sessionId && current.token === previous.token
  }

  async function renew(previous: Session, upgradeLegacy: boolean): Promise<Session | null> {
    if (nativeAuth) {
      const result = await nativeAuth.refresh(previous.sessionId)
      if (!unchanged(previous)) return state.get()
      if (!result) { state.expire(); return null }
      const next = parseSession(result)
      if (!next || next.refreshToken !== undefined || next.sessionId !== previous.sessionId || next.user.id !== previous.user.id) {
        throw new Error('Phản hồi gia hạn phiên không hợp lệ.')
      }
      state.save(next)
      return next
    }
    // Legacy access-only credentials cannot safely recreate a refresh token.
    // Otherwise logging out could be reversed while a JWT remains valid.
    if (!previous.refreshToken) {
      if (unchanged(previous)) state.expire()
      return null
    }
    const response = await fetch(`${baseURL}/api/auth/refresh`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        // The refresh credential is required; access tokens cannot renew sessions.
      },
      body: JSON.stringify({ refreshToken: previous.refreshToken || '' }),
      cache: 'no-store',
      signal: AbortSignal.timeout(15_000),
    })
    const stillCurrent = () => upgradeLegacy ? state.get() === previous : unchanged(previous)
    // Another tab may finish the same legacy upgrade first; adopt its result.
    const upgradedElsewhere = () => {
      const current = state.get()
      return current && current.sessionId === previous.sessionId && current.user.id === previous.user.id &&
        !needsLegacyUpgrade(current) ? current : null
    }
    if (!stillCurrent()) return upgradeLegacy ? upgradedElsewhere() : state.get()
    if (response.status === 401) {
      state.expire()
      return null
    }
    if (!response.ok) throw new Error('Không thể gia hạn phiên. Vui lòng thử lại.')
    const next = parseSession(await response.json())
    if (!next?.refreshToken || next.user.id !== previous.user.id) {
      throw new Error('Phản hồi gia hạn phiên không hợp lệ.')
    }
    if (!stillCurrent()) return upgradeLegacy ? upgradedElsewhere() : state.get()
    if (upgradeLegacy) {
      const access = accessFormat(next.token, previous.user.id)
      if (next.refreshToken !== previous.refreshToken || typeof access?.sid !== 'string' || !sessionUUID.test(access.sid)) {
        throw new Error('Phản hồi gia hạn phiên không hợp lệ.')
      }
    }
    const renewed = { ...next, sessionId: previous.sessionId }
    state.save(renewed)
    return renewed
  }

  function refresh(force = false): Promise<Session | null> {
    const current = state.get()
    if (!current) return Promise.resolve(null)
    const upgrade = needsLegacyUpgrade(current)
    if (pending?.from.sessionId === current.sessionId && (!upgrade || pending.from === current)) return pending.promise
    if (!force && !upgrade && (nativeAuth || current.refreshToken) && !expiresSoon(current.token)) return Promise.resolve(current)
    const operation = { from: current, promise: renew(current, upgrade) }
    pending = operation
    void operation.promise.finally(() => {
      if (pending === operation) pending = undefined
    }).catch(() => undefined)
    return operation.promise
  }

  // Verify the session-bound access JWT through the lightweight Redis-backed
  // Auth endpoint. No refresh rotation or extra PostgreSQL write per mutation.
  function check(): Promise<boolean> {
    const current = state.get()
    if (!current) return Promise.resolve(false)
    const upgrade = needsLegacyUpgrade(current)
    if (checking?.from.sessionId === current.sessionId && (!upgrade || checking.from === current)) return checking.promise
    const operation = { from: current, promise: verify(current, upgrade) }
    checking = operation
    void operation.promise.finally(() => {
      if (checking === operation) checking = undefined
    }).catch(() => undefined)
    return operation.promise
  }

  async function verify(previous: Session, upgradeLegacy: boolean): Promise<boolean> {
    // Only the known pre-sid format needs this one-time server reissue.
    const bound = upgradeLegacy ? await refresh() : previous
    if (!bound || (upgradeLegacy && state.get() !== bound)) return false
    if (!nativeAuth && !bound.refreshToken) {
      if (state.get()?.sessionId === previous.sessionId) state.expire()
      return false
    }
    const response = await fetch(`${baseURL}/api/auth/session/status`, {
      method: 'GET',
      headers: { Authorization: `Bearer ${bound.token}` },
      cache: 'no-store',
      signal: AbortSignal.timeout(15_000),
    })
    if (upgradeLegacy ? state.get() !== bound : !unchanged(bound)) return false
    if (response.status === 401) {
      state.expire()
      return false
    }
    if (!response.ok) throw new Error('Không xác minh được phiên đăng nhập.')
    return true
  }

  async function request(path: string, init: RequestInit = {}, sessionId?: string) {
    const original = state.get()
    if (!original || original.sessionId !== sessionId) throw new Error('Phiên đăng nhập đã thay đổi.')
    const send = (current: Session) => {
      if (state.get()?.sessionId !== sessionId) throw new Error('Phiên đăng nhập đã thay đổi.')
      const headers = new Headers(init.headers)
      headers.set('Authorization', `Bearer ${current.token}`)
      return fetch(`${baseURL}${path}`, { ...init, headers })
    }
    const upgrading = needsLegacyUpgrade(original)
    const ready = await refresh()
    if (!ready || ready.sessionId !== sessionId) throw new Error('Phiên đăng nhập đã hết hạn.')
    const method = (init.method || 'GET').toUpperCase()
    if (method !== 'GET' && method !== 'HEAD' && !await check()) {
      throw new Error('Phiên đăng nhập đã hết hạn.')
    }
    if (upgrading && state.get() !== ready) throw new Error('Phiên đăng nhập đã thay đổi.')
    let response = await send(state.get() || ready)
    if (response.status === 401 && !upgrading) {
      const current = state.get()
      if (!current || current.sessionId !== sessionId) return response
      const next = current.token !== ready.token ? current : await refresh(true)
      if (next && next.sessionId === sessionId) response = await send(next)
    }
    return response
  }

  return { refresh, check, request }
}
