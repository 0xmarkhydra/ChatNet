/**
 * Static inventory for stage-1 frontend mutation audit.
 *
 * This counts direct transport calls with recognizable HTTP methods.
 * Indirect callbacks, dynamic request builders and runtime behavior need
 * manual review; counts are NOT evidence of backend idempotency.
 */
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import ts from 'typescript'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../src')
const sources = ['app', 'features', 'shared', 'platform']
const methodNames = new Set(['apiFetch', 'request', 'fetch', 'api', 'requestPost'])
const writeMethods = new Set(['POST', 'PUT', 'PATCH', 'DELETE'])

function nameOf(node) {
  if (ts.isIdentifier(node)) return node.text
  if (ts.isPropertyAccessExpression(node)) return node.name.text
  return ''
}

function requestMethod(options) {
  if (!options) return 'GET'
  if (!ts.isObjectLiteralExpression(options)) return 'UNKNOWN'
  const entry = options.properties.find(p =>
    (ts.isPropertyAssignment(p) || ts.isShorthandPropertyAssignment(p)) &&
    nameOf(p.name) === 'method')
  if (!entry) return options.properties.some(ts.isSpreadAssignment) ? 'UNKNOWN' : 'GET'
  if (!ts.isPropertyAssignment(entry)) return 'DYNAMIC'
  return ts.isStringLiteralLike(entry.initializer)
    ? entry.initializer.text.toUpperCase()
    : 'DYNAMIC'
}

function featureOf(relativePath) {
  const parts = relativePath.replaceAll('\\', '/').split('/')
  return parts[0] === 'features' ? parts[1] : parts[0]
}

export function inspectSource(relativePath, content) {
  const file = ts.createSourceFile(relativePath, content, ts.ScriptTarget.Latest, true,
    relativePath.endsWith('.tsx') ? ts.ScriptKind.TSX : ts.ScriptKind.TS)
  const found = []
  function visit(node) {
    if (ts.isCallExpression(node) && node.arguments.length && methodNames.has(nameOf(node.expression))) {
      const url = node.arguments[0].getText(file)
      const knownApi = url.includes('/api/') || relativePath.includes('/api/') ||
        relativePath.includes('useApiRequest.')
      if (knownApi) {
        const method = requestMethod(node.arguments[1])
        const position = file.getLineAndCharacterOfPosition(node.getStart(file))
        found.push({
          file: relativePath.replaceAll('\\', '/'),
          line: position.line + 1,
          feature: featureOf(relativePath),
          method,
          write: writeMethods.has(method),
          ambiguous: method === 'DYNAMIC' || method === 'UNKNOWN',
          target: url.slice(0, 140),
        })
      }
    }
    ts.forEachChild(node, visit)
  }
  visit(file)
  return found
}

function walk(directory, entries) {
  if (!fs.existsSync(directory)) return
  for (const item of fs.readdirSync(directory, { withFileTypes: true })) {
    const location = path.join(directory, item.name)
    if (item.isDirectory()) {
      if (!['__tests__', '__snapshots__', 'node_modules', 'dist'].includes(item.name)) walk(location, entries)
    } else if (/\.tsx?$/.test(item.name) && !/\.(test|spec|d)\.tsx?$/.test(item.name)) {
      entries.push(location)
    }
  }
}

export function auditFrontend() {
  const files = []
  for (const source of sources) walk(path.join(root, source), files)
  const calls = files.flatMap(file => inspectSource(path.relative(root, file), fs.readFileSync(file, 'utf8')))
  const groups = new Map()
  for (const item of calls) {
    const g = groups.get(item.feature) ?? { total: 0, writes: 0, dynamic: 0, methods: {} }
    g.total += 1
    if (item.write) g.writes += 1
    if (item.ambiguous) g.dynamic += 1
    g.methods[item.method] = (g.methods[item.method] ?? 0) + 1
    groups.set(item.feature, g)
  }
  return {
    filesScanned: files.length,
    directCalls: calls.length,
    directWrites: calls.filter(item => item.write).length,
    ambiguousMethods: calls.filter(item => item.ambiguous).length,
    featureSummary: Object.fromEntries([...groups].sort(([a], [b]) => a.localeCompare(b))),
    calls,
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  const data = auditFrontend()
  if (process.argv.includes('--json')) console.log(JSON.stringify(data, null, 2))
  else {
    console.log('Frontend transport inventory (static only)')
    console.log('Files:', data.filesScanned, 'Direct calls:', data.directCalls,
      'Known writes:', data.directWrites, 'Dynamic/unknown methods:', data.ambiguousMethods)
    for (const [feature, summary] of Object.entries(data.featureSummary))
      console.log(feature.padEnd(17), 'calls:', String(summary.total).padStart(3),
        'writes:', String(summary.writes).padStart(3),
        'unknown:', String(summary.dynamic).padStart(3),
        JSON.stringify(summary.methods))
    console.log('Re-run with --json for file/line-level evidence.')
  }
}
