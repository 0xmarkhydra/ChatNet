import { afterEach, describe, expect, it, vi } from 'vitest'
import { createSessionClient, type Session } from './session'

const access = (sid?: string, uid = 7) => {
  const encode = (value: object) => btoa(JSON.stringify(value)).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '')
  const iat = Math.floor(Date.now() / 1000)
  return [
    encode({ alg: 'HS256', typ: 'JWT' }),
    encode({ uid, sub: String(uid), username: 'fixture', displayName: 'Fixture', iat, exp: iat + 86400, ...(sid === undefined ? {} : { sid }) }),
    's'.repeat(43),
  ].join('.')
}

const sid = '9e7c4fd2-1f7a-47ed-a13c-306268a4fc1e'
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status })

function fixture(initial?: Partial<Session>, nativeAuth?: { refresh: (sessionId: string) => Promise<Session | null> }) {
  const original: Session = {
    token: access(),
    refreshToken: 'r'.repeat(43),
    sessionId: 'saved-app-session',
    user: { id: 7, email: 'fixture@example.invalid', username: 'fixture', displayName: 'Fixture' },
    ...initial,
  }
  const updated = { ...original, token: access(sid), sessionId: 'wire-session' }
  let current: Session | null = original
  const save = vi.fn((next: Session) => { current = next })
  const expire = vi.fn(() => { current = null })
  const client = createSessionClient('https://fixture.invalid', { get: () => current, save, expire }, nativeAuth)
  const transport = vi.fn<(url: string, init: RequestInit) => Promise<Response>>()
  vi.stubGlobal('fetch', transport)
  return { client, original, updated, transport, save, expire, get: () => current, replace: (value: Session | null) => { current = value } }
}

const pathOf = (url: string) => new URL(url).pathname

afterEach(() => vi.unstubAllGlobals())

describe('locally saved Web sessions from before access tokens carried a session ID', () => {
  it('gets one same-user reissue before mutation preflight and preserves app identity', async () => {
    const { client, original, updated, transport, save, expire, get } = fixture()
    transport.mockImplementation(async (url, init) => {
      const path = pathOf(url)
      if (path === '/api/auth/refresh') {
        expect(init.method).toBe('POST')
        expect(new Headers(init.headers).has('Authorization')).toBe(false)
        expect(JSON.parse(String(init.body))).toEqual({ refreshToken: original.refreshToken })
        return json(updated)
      }
      if (new Headers(init.headers).get('Authorization') !== `Bearer ${updated.token}`) return json({}, 401)
      return path === '/api/auth/session/status' ? new Response(null, { status: 204 }) : json({ ok: true }, 201)
    })

    const [checked, response] = await Promise.all([
      client.check(),
      client.request('/api/posts', { method: 'POST', body: 'unchanged' }, original.sessionId),
    ])
    expect(checked).toBe(true)
    expect(response.status).toBe(201)
    expect(transport.mock.calls.map(([url]) => pathOf(url))).toEqual(['/api/auth/refresh', '/api/auth/session/status', '/api/posts'])
    expect(save).toHaveBeenCalledOnce()
    expect(get()).toMatchObject({ token: updated.token, sessionId: original.sessionId, refreshToken: original.refreshToken })
    expect(expire).not.toHaveBeenCalled()
  })

  it.each([
    ['missing bound sid', (next: Session) => ({ ...next, token: access() })],
    ['invalid bound sid', (next: Session) => ({ ...next, token: access('not-a-uuid') })],
    ['different user', (next: Session) => ({ ...next, token: access(sid, 8), user: { ...next.user, id: 8 } })],
    ['mismatched access user claim', (next: Session) => ({ ...next, token: access(sid, 8) })],
    ['unexpected refresh credential', (next: Session) => ({ ...next, refreshToken: 'x'.repeat(43) })],
  ] as const)('rejects server responses with %s without saving or sending the mutation', async (_, change) => {
    const { client, original, updated, transport, save, expire, get } = fixture()
    transport.mockResolvedValue(json(change(updated)))
    await expect(client.request('/api/posts', { method: 'POST' }, original.sessionId)).rejects.toThrow()
    expect(transport.mock.calls.map(([url]) => pathOf(url))).toEqual(['/api/auth/refresh'])
    expect(save).not.toHaveBeenCalled()
    expect(expire).not.toHaveBeenCalled()
    expect(get()).toBe(original)
  })

  it.each([401, 503, 'offline'] as const)('retains only non-terminal failure state (%s)', async (status) => {
    const { client, original, transport, save, expire, get } = fixture()
    if (status === 'offline') transport.mockRejectedValue(new Error('fixture offline'))
    else transport.mockResolvedValue(json({}, status))
    const result = client.check()
    if (status === 401) {
      await expect(result).resolves.toBe(false)
      expect(expire).toHaveBeenCalledOnce()
      expect(get()).toBeNull()
    } else {
      await expect(result).rejects.toThrow()
      expect(expire).not.toHaveBeenCalled()
      expect(get()).toBe(original)
    }
    expect(transport.mock.calls.map(([url]) => pathOf(url))).toEqual(['/api/auth/refresh'])
    expect(save).not.toHaveBeenCalled()
  })

  it.each([200, 401])('ignores a late migration result after A to B to a distinct A (%s)', async (status) => {
    const { client, original, updated, transport, replace, save, expire, get } = fixture()
    let finish!: (response: Response) => void
    transport.mockImplementation(() => new Promise(resolve => { finish = resolve }))
    const operation = client.check()
    replace({ ...original, sessionId: 'another-login', user: { ...original.user, id: 8 } })
    const newA = { ...original }
    replace(newA)
    finish(json(updated, status))
    await expect(operation).resolves.toBe(false)
    expect(get()).toBe(newA)
    expect(save).not.toHaveBeenCalled()
    expect(expire).not.toHaveBeenCalled()
  })

  it('adopts the same upgrade when another tab saves it first', async () => {
    const { client, original, updated, transport, replace, save, get } = fixture()
    let finish!: (response: Response) => void
    transport.mockImplementation(async url => pathOf(url) === '/api/auth/refresh'
      ? new Promise(resolve => { finish = resolve })
      : json({ ok: true }))
    const response = client.request('/api/posts', {}, original.sessionId)
    await vi.waitFor(() => expect(finish).toBeTypeOf('function'))
    // The storage event from the other tab replaces the object with an upgraded copy.
    const otherTab = { ...updated, sessionId: original.sessionId }
    replace(otherTab)
    finish(json(updated))
    await expect(response).resolves.toMatchObject({ status: 200 })
    expect(save).not.toHaveBeenCalled()
    expect(get()).toBe(otherTab)
  })

  it('ignores a late status denial after the upgraded session is replaced', async () => {
    const { client, updated, transport, replace, expire, get } = fixture()
    let finish!: (response: Response) => void
    let started!: () => void
    const statusStarted = new Promise<void>(resolve => { started = resolve })
    transport.mockImplementation(async url => {
      if (pathOf(url) === '/api/auth/refresh') return json(updated)
      started()
      return new Promise(resolve => { finish = resolve })
    })
    const checking = client.check()
    await statusStarted
    const replacement = { ...get()! }
    replace(replacement)
    finish(json({}, 401))
    await expect(checking).resolves.toBe(false)
    expect(expire).not.toHaveBeenCalled()
    expect(get()).toBe(replacement)
  })

  it('does not renew a second time if the upgraded request returns 401', async () => {
    const { client, original, updated, transport } = fixture()
    transport.mockImplementation(async url => pathOf(url) === '/api/auth/refresh' ? json(updated) : json({}, 401))
    const response = await client.request('/api/posts', {}, original.sessionId)
    expect(response.status).toBe(401)
    expect(transport.mock.calls.map(([url]) => pathOf(url))).toEqual(['/api/auth/refresh', '/api/posts'])
  })

  it.each([{ refreshToken: undefined }, { refreshToken: 'bad' }, { token: access('') }, { token: access(undefined, 8) }, { token: access(sid) }, { token: 'malformed.jwt' }] satisfies Partial<Session>[])('does not activate legacy recovery for %j', async initial => {
    const { client, transport, save, expire } = fixture(initial)
    transport.mockResolvedValue(json({}, 401))
    await expect(client.check()).resolves.toBe(false)
    expect(transport.mock.calls.some(([url]) => pathOf(url) === '/api/auth/refresh')).toBe(false)
    expect(expire).toHaveBeenCalledOnce()
    expect(save).not.toHaveBeenCalled()
  })

  it('keeps the desktop bridge and current session-status path unchanged', async () => {
    const nativeAuth = { refresh: vi.fn<() => Promise<Session | null>>() }
    const { client, original, transport, save, expire } = fixture({ refreshToken: undefined }, nativeAuth)
    transport.mockImplementation(async (url, init) => {
      expect(pathOf(url)).toBe('/api/auth/session/status')
      expect(new Headers(init.headers).get('Authorization')).toBe(`Bearer ${original.token}`)
      return new Response(null, { status: 204 })
    })
    await expect(client.refresh()).resolves.toBe(original)
    await expect(client.check()).resolves.toBe(true)
    expect(nativeAuth.refresh).not.toHaveBeenCalled()
    expect(save).not.toHaveBeenCalled()
    expect(expire).not.toHaveBeenCalled()
  })
})
