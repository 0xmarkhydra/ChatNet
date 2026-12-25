'use strict'

// Exercise the registered Main handlers and preload bridge without native APIs.
const test = require('node:test')
const assert = require('node:assert/strict')
const { readFileSync } = require('node:fs')
const { createRequire } = require('node:module')
const { join } = require('node:path')
const { runInNewContext } = require('node:vm')

function fixture() {
  const source = join(__dirname, '../src/main.cjs')
  const localRequire = createRequire(source)
  const handlers = new Map(), opened = []
  const frame = { url: 'app://soco/index.html' }
  const contents = { mainFrame: frame, send() {} }
  const window = { webContents: contents, isDestroyed: () => false, isVisible: () => true,
    isFocused: () => true, isMinimized: () => false }
  const event = { sender: contents, senderFrame: frame }
  const sessionId = 'a7ce5309-8fb5-4f57-861c-ef54c75db291'
  const broker = { currentScope: () => ({ sessionId, userId: 7 }) }
  for (const name of ['restore', 'verifyEmail', 'refresh', 'logout', 'manage']) {
    broker[name] = (...args) => ({ name, args })
  }
  const app = { commandLine: { getSwitchValue: () => '' }, getPath: () => '/fixture/profile',
    requestSingleInstanceLock: () => true, whenReady: () => new Promise(() => {}),
    on() {}, getVersion: () => 'test', isPackaged: true, setAppUserModelId() {} }
  let displayRequest
  const electron = {
    app, protocol: { registerSchemesAsPrivileged() {} },
    ipcMain: { handle: (channel, handler) => handlers.set(channel, handler) },
    session: { defaultSession: { setDisplayMediaRequestHandler: handler => { displayRequest = handler } } },
    desktopCapturer: { getSources: async () => [{ name: 'Fixture', thumbnail: { toDataURL: () => 'data:image/png;base64,AA==' } }] },
    systemPreferences: { getMediaAccessStatus: () => 'granted' },
    dialog: { showMessageBox: async () => ({ response: 0 }) },
    shell: { openExternal: async url => { opened.push(url) }, beep() {} },
    Notification: class {},
  }
  const requireFixture = name => {
    if (name === 'electron') return electron
    if (name === './auth-vault.cjs') return { createCredentialVault: () => ({}) }
    if (name === './auth-broker.cjs') return { createAuthBroker: () => broker, exactObject: localRequire(name).exactObject }
    if (name === './screenshot-windows.cjs') return { createWindowsScreenReader: () => undefined }
    if (name === './window-lifecycle.cjs') return { createWindowLifecycle: () => ({}) }
    return localRequire(name)
  }
  runInNewContext(readFileSync(source, 'utf8') + '\nmainWindow = fixtureWindow; attachHandlers()', {
    require: requireFixture, process: { ...process, platform: 'win32' }, __dirname: join(__dirname, '../src'),
    fixtureWindow: window, URL, AbortController, setTimeout, clearTimeout, console,
  }, { filename: source })
  return { handlers, event, sessionId, opened, window, request: (...args) => displayRequest(...args) }
}

test('every invoke channel rejects foreign frames and malformed payloads', async () => {
  const f = fixture()
  const cases = [
    ['soco:platform-info', [], null], ['soco:open-external', ['https://chat.codelocal.cloud/'], [null]],
    ['soco:auth:restore', [], ['extra']], ['soco:auth:verify-email', [{}], []],
    ['soco:auth:refresh', [f.sessionId], []], ['soco:auth:logout', [{}], []],
    ['soco:auth:list-sessions', [f.sessionId], []], ['soco:auth:revoke-session', [f.sessionId, 'device'], []],
    ['soco:auth:revoke-others', [f.sessionId], []],
    ['soco:media:status', ['camera'], [null]], ['soco:media:request', ['camera'], [null]],
    ['soco:notification:sync', [{ sessionId: f.sessionId, conversationId: null, unreadCount: 0, enabled: false, sound: false }], [null]],
    ['soco:notification:show', [{ sessionId: f.sessionId, conversationId: 1, eventId: 'event', kind: 'message', senderId: 8, createdAt: '' }], [null]],
    ['soco:notification:clear', [f.sessionId], [null]],
    ['soco:notification:dismiss', [{ sessionId: f.sessionId, kind: 'message', eventId: 'event' }], [null]],
    ['soco:notification:preview', [f.sessionId], [null]],
    ['soco:screen:select', ['expired', null], [null]], ['soco:screenshot:capture', ['include'], [null]],
  ]
  assert.deepEqual([...f.handlers.keys()].sort(), cases.map(([name]) => name).sort())
  for (const [name, valid, invalid] of cases) {
    const handler = f.handlers.get(name)
    await assert.rejects(Promise.resolve().then(() => handler({ sender: {}, senderFrame: f.event.senderFrame }, ...valid)), /Forbidden IPC origin/, name)
    if (invalid) {
      if (name === 'soco:open-external') assert.equal(await handler(f.event, ...invalid), false)
      else if (name.startsWith('soco:auth:') && name !== 'soco:auth:restore') {
        await assert.rejects(Promise.resolve().then(() => handler(f.event, ...invalid)), /AUTH_INVALID_REQUEST/, name)
      } else await assert.rejects(Promise.resolve().then(() => handler(f.event, ...invalid)), undefined, name)
    }
  }
  assert.equal((await f.handlers.get('soco:platform-info')(f.event)).platform, 'win32')
  assert.equal(await f.handlers.get('soco:open-external')(f.event, 'https://chat.codelocal.cloud/'), true)
  assert.deepEqual(f.opened, ['https://chat.codelocal.cloud/'])
  for (const [name, valid] of cases.filter(([name]) => name.startsWith('soco:auth:'))) {
    assert.ok((await f.handlers.get(name)(f.event, ...valid)).name, name)
  }
  assert.equal(await f.handlers.get('soco:media:status')(f.event, 'camera'), 'granted')
  assert.equal((await f.handlers.get('soco:media:request')(f.event, 'camera')).granted, false)
  for (const [name, valid] of cases.filter(([name]) => name.startsWith('soco:notification:'))) {
    await f.handlers.get(name)(f.event, ...valid)
  }
  await assert.rejects(Promise.resolve().then(() => f.handlers.get('soco:screen:select')(f.event, 'expired', null)), /SCREEN_REQUEST_EXPIRED/)
  let streams
  const messages = []
  f.window.webContents.send = (_channel, value) => messages.push(value)
  f.request({ frame: f.event.senderFrame, securityOrigin: 'app://soco', videoRequested: true, userGesture: true },
    result => { streams = result })
  await new Promise(resolve => setImmediate(resolve))
  assert.equal(await f.handlers.get('soco:screen:select')(f.event, messages[0].requestId, null), false)
  assert.deepEqual(streams, {})
  f.window.isVisible = () => false
  await assert.rejects(f.handlers.get('soco:screenshot:capture')(f.event, 'include'), /SCREENSHOT_INACTIVE_WINDOW/)
})

test('preload invokes only registered channels with expected arguments', async () => {
  const f = fixture(), calls = [], listeners = new Map()
  let bridge
  const electron = {
    contextBridge: { exposeInMainWorld: (name, value) => { assert.equal(name, 'socoDesktop'); bridge = value } },
    ipcRenderer: {
      invoke: (name, ...args) => { calls.push([name, args]); return Promise.resolve() },
      on: (name, listener) => listeners.set(name, listener),
      removeListener: (name, listener) => { assert.equal(listeners.get(name), listener); listeners.delete(name) },
    },
  }
  const source = readFileSync(join(__dirname, '../src/preload.cjs'), 'utf8')
  runInNewContext(source, { require: () => electron, process: { platform: 'win32' } })
  const invocations = [
    [() => bridge.getPlatformInfo(), 'soco:platform-info'],
    [() => bridge.openExternal('url'), 'soco:open-external', 'url'],
    ...['preview', 'sync', 'show', 'clear', 'dismiss'].map(action =>
      [() => bridge.notifications[action]('value'), 'soco:notification:' + action, 'value']),
    [() => bridge.media.status('camera'), 'soco:media:status', 'camera'],
    [() => bridge.media.request('camera'), 'soco:media:request', 'camera'],
    [() => bridge.screen.select('id', 0), 'soco:screen:select', 'id', 0],
    [() => bridge.screenshot.capture('include'), 'soco:screenshot:capture', 'include'],
    [() => bridge.auth.restore(), 'soco:auth:restore'],
    [() => bridge.auth.verifyEmail('input'), 'soco:auth:verify-email', 'input'],
    [() => bridge.auth.refresh('id'), 'soco:auth:refresh', 'id'],
    [() => bridge.auth.logout('input'), 'soco:auth:logout', 'input'],
    [() => bridge.auth.listSessions('id'), 'soco:auth:list-sessions', 'id'],
    [() => bridge.auth.revokeSession('id', 'device'), 'soco:auth:revoke-session', 'id', 'device'],
    [() => bridge.auth.revokeOthers('id'), 'soco:auth:revoke-others', 'id'],
  ]
  for (const [invoke, name, ...args] of invocations) {
    await invoke()
    assert.deepEqual(calls.pop(), [name, args])
    assert.ok(f.handlers.has(name), name)
  }
  assert.throws(() => bridge.screenshot.capture('invalid'), /SCREENSHOT_INVALID_MODE/)
  for (const [subscribe, name] of [
    [bridge.notifications.onClicked, 'soco:notification:clicked'],
    [bridge.screen.onPicker, 'soco:screen:picker'],
    [bridge.screenshot.onShortcut, 'soco:screenshot:shortcut'],
    [bridge.auth.onExpired, 'soco:auth:expired'],
  ]) {
    assert.throws(() => subscribe(null), /Callback required/)
    const unsubscribe = subscribe(() => {})
    assert.ok(listeners.has(name))
    unsubscribe()
    assert.equal(listeners.has(name), false)
  }
})
