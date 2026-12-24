'use strict'

const test = require('node:test')
const assert = require('node:assert/strict')
const { EventEmitter } = require('node:events')
const { readFileSync } = require('node:fs')
const { join } = require('node:path')
const { runInNewContext } = require('node:vm')

test('only main-frame document navigation resets native grants and notifications', async () => {
  let window
  const resets = []
  const reset = name => ({ reset: () => resets.push(name) })
  const app = Object.assign(new EventEmitter(), {
    commandLine: { getSwitchValue: () => '' }, getPath: () => '/unused/profile',
    requestSingleInstanceLock: () => true, whenReady: () => Promise.resolve(),
    getVersion: () => 'test', quit() {},
  })
  class BrowserWindow extends EventEmitter {
    constructor() {
      super()
      window = this
      this.webContents = Object.assign(new EventEmitter(), { setWindowOpenHandler() {} })
    }
    loadURL() { return Promise.resolve() }
  }
  const electron = {
    app, BrowserWindow, ipcMain: { handle() {} }, Notification: {},
    protocol: { registerSchemesAsPrivileged() {}, handle() {} },
    session: { defaultSession: { setPermissionRequestHandler() {}, setPermissionCheckHandler() {},
      webRequest: { onBeforeRequest() {} } } },
  }
  const modules = {
    electron,
    './auth-vault.cjs': { createCredentialVault: () => ({}) },
    './auth-broker.cjs': { createAuthBroker: () => ({}) },
    './auth-ipc.cjs': { registerAuthIPC() {} },
    './media-permissions.cjs': { createMediaPermissions: () => reset('media'), registerMediaIPC() {} },
    './screen-capture.cjs': { registerScreenCapture: () => reset('screen') },
    './screenshot.cjs': { registerScreenshotCapture: () => ({ ...reset('screenshot'), attach() {} }) },
    './screenshot-windows.cjs': { createWindowsScreenReader() {} },
    './notifications.cjs': { createNativeNotifications: () => reset('notification'), registerNotificationIPC() {} },
    './window-lifecycle.cjs': { createWindowLifecycle: () => ({ visibleBounds: () => ({}), attach() {} }) },
    './ipc-policy.cjs': {},
  }
  const source = readFileSync(join(__dirname, '../src/main.cjs'), 'utf8')
  runInNewContext(source, {
    require: name => name in modules ? modules[name] : require(name),
    __dirname: join(__dirname, '../src'), process: { argv: [], platform: 'test' },
    console, URL, Response, Headers,
  })
  await new Promise(resolve => setImmediate(resolve))
  assert.ok(window, 'Main window was created')
  window.webContents.emit('did-start-navigation', { isMainFrame: true, isSameDocument: true })
  window.webContents.emit('did-start-navigation', { isMainFrame: false, isSameDocument: false })
  assert.deepEqual(resets, [])
  window.webContents.emit('did-start-navigation', { isMainFrame: true, isSameDocument: false })
  assert.deepEqual(resets, ['media', 'screen', 'notification', 'screenshot'])
  window.webContents.emit('render-process-gone')
  assert.equal(resets.length, 8)
})
