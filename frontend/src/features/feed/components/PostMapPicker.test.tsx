import { MapAddressSearch } from '@/shared/ui/MapAddressSearch'
// @vitest-environment jsdom
import { act } from 'react'
import { createRoot } from 'react-dom/client'
import { afterEach, expect, it, vi } from 'vitest'
import PostMapPicker from './PostMapPicker'

const library = vi.hoisted(() => vi.fn())
vi.mock('@googlemaps/js-api-loader', () => ({ setOptions: vi.fn(), importLibrary: library }))
const mapMock = vi.hoisted(() => ({
  listeners: new Map<string, (event?: unknown) => void>(),
  markerRemoved: vi.fn(),
  mapRemoved: vi.fn(),
  mapInit: vi.fn(),
  onConfirm: vi.fn(),
}));
// The renderer and its worker are outside this pin lifecycle harness.
vi.mock("maplibre-gl/dist/maplibre-gl-worker.mjs?worker&url", () => ({ default: "/test-maplibre-worker.js" }));
vi.mock("maplibre-gl", () => ({
  setWorkerUrl: vi.fn(),
  Map: class {
    constructor(options: unknown) {
      mapMock.mapInit(options)
    }
    on(event: string, callback: (data: unknown) => void) {
      mapMock.listeners.set(event, callback)
    }
    addControl() {}
    resize() {}
    remove() {
      mapMock.mapRemoved()
    }
    isStyleLoaded() {
      return true
    }
    queryRenderedFeatures() {
      return []
    }
  },
  Marker: class {
    on(event: string, callback: () => void) {
      mapMock.listeners.set(event, callback)
    }
    getLngLat() {
      return { wrap: () => ({ lat: 21, lng: 105 }) }
    }
    setLngLat() {
      return this
    }
    addTo() {
      return this
    }
    remove() {
      mapMock.markerRemoved()
    }
  },
  NavigationControl: class {},
}))
vi.stubGlobal('IS_REACT_ACT_ENVIRONMENT', true)
vi.stubGlobal(
  'ResizeObserver',
  class {
    observe() {}
    disconnect() {}
  },
)

afterEach(() => {
  vi.unstubAllEnvs()
  mapMock.listeners.clear()
  for (const spy of [mapMock.mapInit, mapMock.mapRemoved, mapMock.markerRemoved, mapMock.onConfirm])
    spy.mockClear()
})

it('initializes from an existing pin and cleans up the map and marker on unmount', () => {
  const container = document.createElement('div')
  document.body.append(container)
  const root = createRoot(container)
  const value = 'Hà Nội [map:21.03,105.85]'
  vi.stubEnv('VITE_GOOGLE_MAPS_API_KEY', '')
  act(() => root.render(<PostMapPicker value={value} disabled={false} onConfirm={mapMock.onConfirm} />))
  expect(mapMock.mapInit).toHaveBeenCalledTimes(1)
  act(() => mapMock.listeners.get('load')?.())
  expect(
    container.querySelector<HTMLInputElement>('input:not([type=search]):not([type=checkbox])')?.value,
  ).toBe('Hà Nội')
  act(() => root.unmount())
  expect(mapMock.markerRemoved).toHaveBeenCalledTimes(1)
  expect(mapMock.mapRemoved).toHaveBeenCalledTimes(1)
  container.remove()
})

it('does not retain an old marker after selecting a new point', () => {
  const container = document.createElement('div')
  document.body.append(container)
  const root = createRoot(container)
  vi.stubEnv('VITE_GOOGLE_MAPS_API_KEY', '')
  act(() => root.render(<PostMapPicker value="" disabled={false} onConfirm={mapMock.onConfirm} />))
  act(() => mapMock.listeners.get('load')?.())
  act(() =>
    mapMock.listeners.get('click')?.({
      lngLat: { wrap: () => ({ lat: 20, lng: 106 }) },
      point: { x: 1, y: 2 },
    }),
  )
  expect(container.textContent).toContain('20.000000')
  act(() => mapMock.listeners.get('dragend')?.())
  expect(container.textContent).toContain('21.000000')
  act(() => root.unmount())
  expect(mapMock.markerRemoved).toHaveBeenCalledTimes(2)
  container.remove()
})

it('selects the coordinates and name returned by Google Places', async () => {
  vi.stubEnv('VITE_GOOGLE_MAPS_API_KEY', 'test-only')
  const container = document.createElement('div')
  const root = createRoot(container)
  const input = document.createElement('div')
  const center = vi.fn()
  const listener = () => ({ remove: vi.fn() })
  const fetchFields = vi.fn(async () => undefined)
  library.mockResolvedValue({
    Map: class {
      addListener = listener
      setCenter = center
      setZoom = vi.fn()
    },
    AdvancedMarkerElement: class {
      addListener = listener
    },
    PlaceAutocompleteElement: vi.fn(function () {
      return input
    }),
  })
  try {
    await act(async () =>
      root.render(<PostMapPicker value="" disabled={false} onConfirm={mapMock.onConfirm} />),
    )
    const placePrediction = {
      mainText: { text: 'Lake' },
      toPlace: () => ({ fetchFields, location: { lat: () => 21, lng: () => 105 } }),
    }
    await act(async () => {
      input.dispatchEvent(Object.assign(new Event('gmp-select'), { placePrediction }))
    })
    expect(center).toHaveBeenCalledWith({ lat: 21, lng: 105 })
    expect(fetchFields).toHaveBeenCalledTimes(1)
    act(() => container.querySelectorAll('button').item(1).click())
    expect(mapMock.onConfirm).toHaveBeenCalledWith({ latitude: 21, longitude: 105, name: 'Lake' })
  } finally {
    act(() => root.unmount())
    vi.unstubAllEnvs()
    vi.restoreAllMocks()
  }
})

it('debounces address queries and selects valid Photon coordinates by keyboard', async () => {
  vi.useFakeTimers()
  const host = document.createElement('div')
  const root = createRoot(host)
  const select = vi.fn()
  const fetcher = vi.spyOn(globalThis, 'fetch').mockResolvedValue(
    Response.json({
      features: [
        { geometry: { coordinates: [0, 200] }, properties: { name: 'bad' } },
        { geometry: { coordinates: [105, 21] }, properties: { name: 'Lake', city: 'Hanoi' } },
      ],
    }),
  )
  try {
    act(() => root.render(<MapAddressSearch disabled={false} onSelect={select} />))
    const input = host.querySelector('input')!
    const change = (value: string) =>
      act(() => {
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!.call(input, value)
        input.dispatchEvent(new Event('input', { bubbles: true }))
      })
    change('Ha')
    await act(async () => {
      await vi.advanceTimersByTimeAsync(600)
    })
    expect(fetcher).not.toHaveBeenCalled()
    change('Han')
    change('Hanoi')
    await act(async () => {
      await vi.advanceTimersByTimeAsync(510)
    })
    expect(fetcher).toHaveBeenCalledTimes(1)
    expect(host.querySelectorAll('[role=option]')).toHaveLength(1)
    act(() => {
      input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }))
    })
    expect(select).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'Lake', longitude: 105, latitude: 21 }),
    )
  } finally {
    act(() => root.unmount())
    fetcher.mockRestore()
    vi.useRealTimers()
  }
})

it('resolves only the final dropped pin and keeps the selected coordinates', async () => {
  vi.stubEnv('VITE_GOOGLE_MAPS_API_KEY', '')
  vi.useFakeTimers()
  const host = document.createElement('div')
  const root = createRoot(host)
  const fetcher = vi
    .spyOn(globalThis, 'fetch')
    .mockResolvedValue(
      Response.json({
        features: [
          {
            geometry: { coordinates: [105.0001, 21.0001] },
            properties: { name: 'Cafe', housenumber: '12', street: 'Lake St', city: 'Hanoi' },
          },
        ],
      }),
    )
  try {
    act(() => root.render(<PostMapPicker value="" disabled={false} onConfirm={mapMock.onConfirm} />))
    act(() => mapMock.listeners.get('load')?.())
    act(() => mapMock.listeners.get('click')?.({ lngLat: { wrap: () => ({ lat: 20, lng: 106 }) } }))
    act(() => mapMock.listeners.get('dragend')?.())
    await act(async () => {
      await vi.advanceTimersByTimeAsync(450)
    })
    expect(fetcher).toHaveBeenCalledTimes(1)
    expect(String(fetcher.mock.calls[0][0])).toContain('/reverse?lat=21.0000&lon=105.0000')
    act(() => host.querySelectorAll('button').item(1).click())
    expect(mapMock.onConfirm).toHaveBeenCalledWith({
      latitude: 21,
      longitude: 105,
      name: 'Cafe, 12 Lake St, Hanoi',
    })
  } finally {
    act(() => root.unmount())
    fetcher.mockRestore()
    vi.useRealTimers()
  }
})
