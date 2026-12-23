'use strict'

const assert = require('node:assert/strict')
const { readFileSync } = require('node:fs')
const { createRequire } = require('node:module')
const { resolve } = require('node:path')
const test = require('node:test')
const { runInNewContext } = require('node:vm')

const lifecyclePath = resolve(__dirname, '../src/window-lifecycle.cjs')
const requireLifecycleDependency = createRequire(lifecyclePath)
const trayLogo = requireLifecycleDependency('./tray-icon.cjs')

function badgeHarness(platform = 'win32', initialDisplays) {
  const overlayCalls = []
  const flashes = []
  const events = new Map()
  const state = { minimized: false, focused: false, visible: true, destroyed: false, maximized: false, normalBounds: null }
  const tooltips = []
  const trayIcons = []
  const dockBadges = []
  const trayTitles = []
  const display = { id: 1, workArea: { x: 0, y: 0, width: 1440, height: 900 } }
  let displaySnapshot = initialDisplays ?? { primary: display, all: [display] }
  let primaryCalls = 0
  const screenEvents = new Map()
  const appEvents = new Map()
  const workAreas = []
  const restoredBounds = []
  const windowOperations = []
  const windowState = requireLifecycleDependency('./window-state.cjs')
  const electron = {
    app: { getPath: () => '/unused-electron-user-data', on(event, listener) { appEvents.set(event, listener) }, dock: platform === 'darwin' ? { setBadge: label => dockBadges.push(label) } : undefined },
    screen: {
      getPrimaryDisplay() { primaryCalls++; return displaySnapshot.primary },
      getAllDisplays: () => displaySnapshot.all,
      on(event, listener) { screenEvents.set(event, listener) },
      removeListener(event, listener) {
        if (screenEvents.get(event) === listener) screenEvents.delete(event)
      },
    },
    Menu: { buildFromTemplate: items => items, setApplicationMenu() {} },
    Tray: class {
      constructor(icon) { trayIcons.push(icon) }
      setTitle(title) { trayTitles.push(title) }
      setToolTip(text) { tooltips.push(text) }
      on() {}
      setContextMenu() {}
      destroy() {}
    },
    nativeImage: {
      createFromDataURL(source) { return image(source) },
      createFromBitmap(source, size) { return { source, size } },
    },
  }
  function image(source) {
    return { source, resize: () => image(source), isEmpty: () => false }
  }
  const captureAreas = areas => workAreas.push(Array.from(areas))
  const fakeWindowState = {
    readWindowState(_path, areas) { captureAreas(areas); return {} },
    normalizeWindowState(state, areas) { captureAreas(areas); return windowState.normalizeWindowState(state, areas) },
  }
  const module = { exports: {} }
  runInNewContext(readFileSync(lifecyclePath, 'utf8'), {
    module,
    require: id => id === 'electron' ? electron : id === './window-state.cjs' ? fakeWindowState : requireLifecycleDependency(id),
    process: { platform },
    clearTimeout,
  }, { filename: lifecyclePath })
  const window = {
    isDestroyed: () => state.destroyed,
    isFocused: () => state.focused,
    isVisible: () => state.visible,
    isMinimized: () => state.minimized,
    isMaximized: () => state.maximized,
    getNormalBounds: () => state.normalBounds,
    unmaximize() { state.maximized = false; windowOperations.push(['unmaximize']) },
    maximize() { state.maximized = true; windowOperations.push(['maximize']) },
    setBounds(bounds) { restoredBounds.push(bounds); windowOperations.push(['setBounds', bounds]) },
    flashFrame(flag) { flashes.push(flag) },
    on(event, listener) { events.set(event, listener) },
    setOverlayIcon(icon, description) { overlayCalls.push({ icon, description }) },
  }
  return { ...module.exports.createWindowLifecycle(() => window, () => {}), overlayCalls, tooltips, trayIcons, dockBadges, trayTitles, state, window, events, flashes,
    workAreas, restoredBounds, windowOperations, primaryCalls: () => primaryCalls, screenEvents, appEvents,
    setDisplaySnapshot: next => { displaySnapshot = next },
  }
}

test('Windows taskbar badge caps the unread label and clears on zero or unavailable', () => {
  const lifecycle = badgeHarness()
  for (const count of [0, 1, 99, 100, null, 2, 0]) lifecycle.setUnread(count)
  assert.deepEqual(lifecycle.overlayCalls.map(call => [Boolean(call.icon), call.description]), [
    [false, ''],
    [true, '1 tin nhắn chưa đọc'],
    [true, '99 tin nhắn chưa đọc'],
    [true, '99+ tin nhắn chưa đọc'],
    [false, ''],
    [true, '2 tin nhắn chưa đọc'],
    [false, ''],
  ])
  assert.ok(lifecycle.tooltips.includes('Sovo — chưa đồng bộ số tin chưa đọc'))
  assert.equal(lifecycle.tooltips.at(-1), 'Sovo')
})

test('Windows unread indication uses a dedicated 16×16 overlay without changing the tray logo', () => {
  const lifecycle = badgeHarness()
  lifecycle.setUnread(3)
  const { icon, description } = lifecycle.overlayCalls.at(-1)
  assert.ok(icon, 'Unread messages should continue to have an indicator')
  assert.equal(description, '3 tin nhắn chưa đọc')
  assert.notEqual(icon.source, trayLogo, 'The app icon already represents Sovo; the overlay must not reuse the tray logo')
  assert.deepEqual(lifecycle.trayIcons.map(image => image.source), [trayLogo])
  assert.deepEqual([icon.size.width, icon.size.height], [16, 16])
  assert.equal(icon.source.length, 16 * 16 * 4)
  lifecycle.setUnread(12)
  assert.notDeepEqual(lifecycle.overlayCalls.at(-1).icon.source, icon.source)
  lifecycle.setUnread(99)
  const ninetyNine = lifecycle.overlayCalls.at(-1).icon.source
  lifecycle.setUnread(100)
  const capped = lifecycle.overlayCalls.at(-1).icon.source
  assert.notDeepEqual(capped, ninetyNine, 'the plus glyph is visible at 100')
  lifecycle.setUnread(1200)
  assert.deepEqual(lifecycle.overlayCalls.at(-1).icon.source, capped)
})

for (const platform of ['darwin', 'linux']) {
  test(`Unread updates leave the tray icon unchanged and skip Windows overlays on ${platform}`, () => {
    const lifecycle = badgeHarness(platform)
    for (const count of [100, 0]) lifecycle.setUnread(count)
    lifecycle.requestAttention()
    assert.deepEqual(lifecycle.overlayCalls, [])
    assert.deepEqual(lifecycle.flashes, [])
    assert.deepEqual(lifecycle.trayIcons.map(image => image.source), [trayLogo])
    if (platform === 'darwin') {
      assert.deepEqual(lifecycle.dockBadges, ['99+', ''])
      assert.deepEqual(lifecycle.trayTitles, ['99+', ''])
    }
  })
}

test('a background or minimized window flashes once and reads back the red marker', () => {
  const lifecycle = badgeHarness()
  lifecycle.attach(lifecycle.window)
  lifecycle.setUnread(1)
  assert.deepEqual(lifecycle.flashes, [], 'sync alone must not flash')
  const markerPixel = (15 * 16 + 8) * 4
  assert.equal(lifecycle.overlayCalls.at(-1).icon.source[markerPixel + 3], 0)
  lifecycle.state.minimized = true
  lifecycle.state.visible = false
  lifecycle.requestAttention()
  lifecycle.requestAttention()
  assert.deepEqual(lifecycle.flashes, [true], 'coalesce repeated requests')
  const bitmap = lifecycle.overlayCalls.at(-1).icon.source
  assert.ok(bitmap[markerPixel + 3] > 0 && bitmap[markerPixel + 2] > bitmap[markerPixel + 1])

  lifecycle.state.minimized = false
  lifecycle.state.visible = true
  lifecycle.state.focused = true
  lifecycle.events.get('focus')()
  assert.deepEqual(lifecycle.flashes, [true, false])
  assert.equal(lifecycle.overlayCalls.at(-1).description, '1 tin nhắn chưa đọc')
  assert.equal(lifecycle.overlayCalls.at(-1).icon.source[markerPixel + 3], 0)
  lifecycle.requestAttention()
  assert.deepEqual(lifecycle.flashes, [true, false], 'never flash a focused window')

  lifecycle.state.focused = false
  lifecycle.state.visible = false
  lifecycle.requestAttention()
  assert.deepEqual(lifecycle.flashes, [true, false], 'do not reopen a window hidden to the tray')
  lifecycle.state.visible = true
  lifecycle.requestAttention()
  lifecycle.setUnread(2, false)
  assert.deepEqual(lifecycle.flashes, [true, false, true, false], 'turning notifications off stops attention')
  assert.ok(lifecycle.overlayCalls.at(-1).icon, 'turning notifications off leaves the count')
  lifecycle.requestAttention()
  lifecycle.setUnread(0)
  assert.deepEqual(lifecycle.flashes, [true, false, true, false, true, false])
  assert.equal(lifecycle.overlayCalls.at(-1).icon, null)
})

test('every count uses the same round silhouette with a smooth transparent edge', () => {
  const { drawTaskbarBadge } = requireLifecycleDependency('./taskbar-badge.cjs')
  const alpha = (image, x, y) => image[(y * 16 + x) * 4 + 3]
  const single = drawTaskbarBadge('3', false)
  const double = drawTaskbarBadge('12', false)
  const capped = drawTaskbarBadge('99+', false)
  assert.equal(alpha(single, 2, 1), 0, 'the corner outside the circle must be transparent')
  assert.ok(single.some((value, i) => i % 4 === 3 && value > 0 && value < 255), 'smooth the circle edge')
  assert.deepEqual([...single.subarray((16 + 8) * 4, (16 + 9) * 4)], [13, 0, 235, 255], 'keep the circle red without a white ring')
  assert.equal(alpha(single, 8, 7), 255)
  for (let y = 0; y < 16; y++) {
    for (let x = 0; x < 16; x++) {
      assert.equal(alpha(single, x, y), alpha(double, x, y))
      assert.equal(alpha(single, x, y), alpha(capped, x, y))
    }
  }
})

test('window bounds use one primary display snapshot per enumeration and refresh on hotplug', () => {
  const primary = { id: 1, workArea: { x: 0, y: 0, width: 1440, height: 900 } }
  const secondary = { id: 2, workArea: { x: 1440, y: 0, width: 1600, height: 1000 } }
  const replacement = { id: 3, workArea: { x: 3040, y: 0, width: 1600, height: 1000 } }
  const lifecycle = badgeHarness('win32', { primary, all: [secondary, primary] })

  assert.equal(lifecycle.primaryCalls(), 1)
  assert.deepEqual(lifecycle.workAreas, [[primary.workArea, secondary.workArea]])
  assert.deepEqual(lifecycle.visibleBounds(), { x: 100, y: 50, width: 1240, height: 800 })
  assert.equal(lifecycle.primaryCalls(), 2)

  lifecycle.setDisplaySnapshot({ primary: secondary, all: [replacement, secondary] })
  lifecycle.screenEvents.get('display-removed')()
  assert.equal(lifecycle.primaryCalls(), 3)
  assert.deepEqual(lifecycle.workAreas[2], [secondary.workArea, replacement.workArea])
  assert.deepEqual(lifecycle.restoredBounds, [{ x: 1620, y: 100, width: 1240, height: 800 }])
})

test('display metrics reframe the maximized window once and skip a destroyed window', () => {
  const lifecycle = badgeHarness()
  lifecycle.state.maximized = true
  lifecycle.state.normalBounds = { x: 1500, y: 50, width: 1240, height: 800 }
  const smaller = { id: 1, workArea: { x: 0, y: 0, width: 1024, height: 720 } }
  lifecycle.setDisplaySnapshot({ primary: smaller, all: [smaller] })

  lifecycle.screenEvents.get('display-metrics-changed')()
  assert.deepEqual(lifecycle.windowOperations, [
    ['unmaximize'],
    ['setBounds', smaller.workArea],
    ['maximize'],
  ])
  assert.equal(lifecycle.state.maximized, true)

  lifecycle.windowOperations.length = 0
  lifecycle.state.destroyed = true
  lifecycle.screenEvents.get('display-metrics-changed')()
  assert.deepEqual(lifecycle.windowOperations, [])
})

test('quit unregisters each display lifecycle listener', () => {
  const lifecycle = badgeHarness()
  const displayEvents = ['display-removed', 'display-metrics-changed']
  for (const name of displayEvents) assert.equal(typeof lifecycle.screenEvents.get(name), 'function')

  lifecycle.appEvents.get('will-quit')()
  for (const name of displayEvents) assert.equal(lifecycle.screenEvents.has(name), false)
})
