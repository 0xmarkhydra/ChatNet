import { readdirSync, readFileSync } from 'node:fs'
import { join, relative, sep } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const methods = new Set(['get', 'post', 'put', 'patch', 'delete', 'head', 'options'])

export function parseRoutes(source, file) {
  const routes = []
  for (const match of source.matchAll(/"((?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)) (\/api\/[^"]*)"/g)) {
    const suffix = source.slice(match.index + match[0].length)
    if (/^\s*\+/.test(suffix)) {
      // The notification actions are registered in a loop in feed/main.go.
      const loop = source.slice(0, match.index).match(/range \[\]string\{([^}]+)\}\s*\{[^{}]*$/)
      if (!/^\s*\+\s*action\b/.test(suffix) || !loop) throw new Error('Unrecognized dynamic route in ' + file)
      for (const action of loop[1].matchAll(/"([^"]+)"/g)) routes.push([match[1], match[2] + action[1]])
    } else routes.push([match[1], match[2]])
  }
  // Marketplace registers routes with separate method and path arguments.
  for (const match of source.matchAll(/\badd\(\s*"((?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS))"\s*,\s*"(\/api\/[^"]*)"/g)) {
    routes.push([match[1], match[2]])
  }
  const constants = new Map([...source.matchAll(/\bconst\s+(\w+)\s*=\s*"(\/api\/[^"]*)"/g)]
    .map(([, name, path]) => [name, path]))
  for (const match of source.matchAll(/"((?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)) "\s*\+\s*(\w+)(?:\s*\+\s*"([^"]*)")?/g)) {
    if (!constants.has(match[2])) throw new Error('Unrecognized route constant in ' + file)
    routes.push([match[1], constants.get(match[2]) + (match[3] ?? '')])
  }
  return routes
}

export function collectRoutes(directory = join(root, 'backend', 'cmd')) {
  const routes = new Map()
  function visit(path) {
    for (const entry of readdirSync(path, { withFileTypes: true })) {
      const file = join(path, entry.name)
      if (entry.isDirectory()) visit(file)
      else if (entry.name.endsWith('.go') && !entry.name.endsWith('_test.go')) {
        const source = relative(root, file).split(sep).join('/')
        for (const [method, route] of parseRoutes(readFileSync(file, 'utf8'), source)) {
          routes.set(method + ' ' + route, source)
        }
      }
    }
  }
  visit(directory)
  return routes
}

export function compareRoutes(routes, paths) {
  const documented = new Set()
  for (const [path, operations] of Object.entries(paths)) {
    for (const method of Object.keys(operations)) {
      if (methods.has(method)) documented.add(method.toUpperCase() + ' ' + path)
    }
  }
  return {
    missing: [...routes.keys()].filter(route => !documented.has(route)).sort(),
    extra: [...documented].filter(route => !routes.has(route)).sort(),
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  const api = JSON.parse(readFileSync(join(root, 'docs/03-interfaces/openapi.json'), 'utf8'))
  const routes = collectRoutes()
  const { missing, extra } = compareRoutes(routes, api.paths)
  if (missing.length || extra.length) {
    console.error('Missing from OpenAPI:', missing, 'Absent from source:', extra)
    process.exitCode = 1
  } else console.log('PASS: ' + routes.size + ' API operations match source')
}
