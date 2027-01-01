import { readdirSync, readFileSync } from 'node:fs'
import { join, relative, sep } from 'node:path'
import { fileURLToPath } from 'node:url'

const root = fileURLToPath(new URL('../', import.meta.url))
const methods = new Set(['get', 'post', 'put', 'patch', 'delete', 'head', 'options'])

// Resolve literal range bindings only while the route is inside that loop.
// Ignore braces in quoted strings (including path parameters), raw strings and comments.
function loopValues(source, index, name) {
  // The array itself contains path braces; match strings rather than brace text.
  const literalLoops = [...source.matchAll(/for\s+_,\s*(\w+)\s*:=\s*range\s*\[\]string\{\s*((?:"[^"]*"\s*,?\s*)+)\}\s*\{/g)]
  for (const loop of literalLoops.reverse()) {
    if (loop[1] !== name || loop.index >= index) continue
    const body = source.slice(loop.index + loop[0].length, index)
    let depth = 1
    for (const token of body.matchAll(/"(?:\\.|[^"\\])*"|\x60[^\x60]*\x60|\/\/[^\n]*|\/\*[\s\S]*?\*\/|[{}]/g)) {
      if (token[0] === '{') depth++
      if (token[0] === '}' && --depth === 0) break
    }
    if (depth > 0) return [...loop[2].matchAll(/"([^"]*)"/g)].map(match => match[1])
  }
  return null
}

export function parseRoutes(source, file) {
  const routes = []
  for (const match of source.matchAll(/"((?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)) (\/api\/[^"]*)"/g)) {
    const suffix = source.slice(match.index + match[0].length)
    if (/^\s*\+/.test(suffix)) {
      const variable = suffix.match(/^\s*\+\s*(\w+)\b/)
      const values = variable && loopValues(source, match.index, variable[1])
      if (!values) throw new Error('Unrecognized dynamic route in ' + file)
      for (const value of values) routes.push([match[1], match[2] + value])
    } else routes.push([match[1], match[2]])
  }
  // Marketplace registers routes with separate method and path arguments.
  for (const match of source.matchAll(/\b(?:add|order)\(\s*"((?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS))"\s*,\s*"(\/api\/[^"]*)"/g)) {
    routes.push([match[1], match[2]])
  }
  const constants = new Map([...source.matchAll(/\bconst\s+(\w+)\s*=\s*"(\/api\/[^"]*)"/g)]
    .map(([, name, path]) => [name, path]))
  for (const match of source.matchAll(/"((?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)) "\s*\+\s*(\w+)(?:\s*\+\s*"([^"]*)")?/g)) {
    const values = constants.has(match[2]) ? [constants.get(match[2])] : loopValues(source, match.index, match[2])
    if (!values || values.some(value => !value.startsWith('/api/'))) throw new Error('Unrecognized route constant in ' + file)
    for (const value of values) routes.push([match[1], value + (match[3] ?? '')])
  }
  // Nested literal method and base loops (travel expense detail).
  for (const match of source.matchAll(/mux\.Handle(?:Func)?\(\s*(\w+)\s*\+\s*" "\s*\+\s*(\w+)\s*\+\s*"([^"]*)"/g)) {
    const verbs = loopValues(source, match.index, match[1])
    const bases = loopValues(source, match.index, match[2])
    if (!verbs || !bases || verbs.some(verb => !methods.has(verb.toLowerCase())) || bases.some(base => !base.startsWith('/api/'))) {
      throw new Error('Unrecognized nested route in ' + file)
    }
    for (const verb of verbs) for (const base of bases) routes.push([verb, base + match[3]])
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

export function openApiOperations(paths) {
  const operations = new Map()
  for (const [path, entry] of Object.entries(paths)) {
    for (const [method, operation] of Object.entries(entry)) {
      if (methods.has(method)) operations.set(method.toUpperCase() + ' ' + path, operation)
    }
  }
  return operations
}

export function compareRoutes(routes, paths) {
  const documented = openApiOperations(paths)
  return {
    missing: [...routes.keys()].filter(route => !documented.has(route)).sort(),
    extra: [...documented.keys()].filter(route => !routes.has(route)).sort(),
  }
}

// Bind each catalog row to its own method, path and source location.
export function parseCatalog(source) {
  const entries = new Map()
  const duplicates = new Set()
  const pattern = /^\| (GET|POST|PATCH|PUT|DELETE|HEAD|OPTIONS) \| (\/api\/[^ ]+) \| \[[^\]]+\]\(\.\.\/\.\.\/([^#)]+)#L(\d+)\) \|\r?$/gm
  for (const [, method, route, file, line] of source.matchAll(pattern)) {
    const id = method + ' ' + route
    if (entries.has(id)) duplicates.add(id)
    else entries.set(id, { file, line: Number(line) })
  }
  return { entries, duplicates: [...duplicates].sort() }
}

export function catalogLocationMatches(entries, id, operation) {
  const row = entries.get(id)
  return !!row && row.file === operation['x-source'] && row.line === operation['x-source-line']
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
