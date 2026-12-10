import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import ts from 'typescript'

// Composition wiring can pass API clients and setters. It must not own direct
// I/O or raw effect lifecycles. These checks deliberately do not impose a LOC limit.
export function collectCompositionViolations(source) {
  const tree = ts.createSourceFile('AuthedApp.tsx', source, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
  const violations = []
  const blocked = new Set(['fetch', 'apiFetch', 'useEffect', 'useLayoutEffect', 'useInsertionEffect'])
  for (const node of tree.statements) {
    if (!ts.isImportDeclaration(node)) continue
    const bindings = node.importClause?.namedBindings
    if (bindings && ts.isNamedImports(bindings)) {
      for (const element of bindings.elements) {
        if (blocked.has((element.propertyName ?? element.name).text)) blocked.add(element.name.text)
      }
    }
  }
  function visit(node) {
    if (ts.isCallExpression(node)) {
      const callee = node.expression
      const name = ts.isIdentifier(callee) ? callee.text : ts.isPropertyAccessExpression(callee) ? callee.name.text : null
      if (name && blocked.has(name)) {
        const line = tree.getLineAndCharacterOfPosition(node.getStart(tree)).line + 1
        violations.push(line + ': direct ' + name + ' call belongs in an owning hook or module')
      }
    }
    if (ts.isIdentifier(node) && ['localStorage', 'sessionStorage', 'indexedDB'].includes(node.text)) {
      const line = tree.getLineAndCharacterOfPosition(node.getStart(tree)).line + 1
      violations.push(line + ': direct storage access belongs in an owning module')
    }
    ts.forEachChild(node, visit)
  }
  visit(tree)
  return violations
}
// Relative ratchet: no mutable baseline or arbitrary target. Count syntax nodes
// as well as lines so compressing formatting does not hide new responsibilities.
export function measureComposition(source) {
  const tree = ts.createSourceFile('AuthedApp.tsx', source, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
  const stateHooks = new Set(['useState', 'useScopedState', 'useReducer', 'useRef'])
  for (const node of tree.statements) {
    if (!ts.isImportDeclaration(node)) continue
    const bindings = node.importClause?.namedBindings
    if (bindings && ts.isNamedImports(bindings)) {
      for (const element of bindings.elements) {
        if (stateHooks.has((element.propertyName ?? element.name).text)) stateHooks.add(element.name.text)
      }
    }
  }
  let syntaxNodes = 0
  let localStateSites = 0
  function visit(node) {
    syntaxNodes++
    if (ts.isCallExpression(node)) {
      const callee = node.expression
      const name = ts.isIdentifier(callee) ? callee.text : ts.isPropertyAccessExpression(callee) ? callee.name.text : null
      if (name && stateHooks.has(name)) localStateSites++
    }
    ts.forEachChild(node, visit)
  }
  visit(tree)
  return { lines: source.split(/\r?\n/).filter(line => line.trim()).length, syntaxNodes, localStateSites }
}

export function collectGrowthViolations(previous, next) {
  const before = measureComposition(previous)
  const after = measureComposition(next)
  return Object.keys(before).filter(key => after[key] > before[key])
    .map(key => `${key}: ${before[key]} -> ${after[key]} (+${after[key] - before[key]}). Move feature responsibilities out of AuthedApp.`)
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const source = fs.readFileSync(new URL('../src/app/AuthedApp.tsx', import.meta.url), 'utf8')
  const violations = collectCompositionViolations(source)
  assert.equal(violations.length, 0, 'AuthedApp composition violations:\n' + violations.join('\n'))
  console.log('PASS: AuthedApp has no direct network/storage I/O or raw effects')
  const args = process.argv.slice(2)
  if (args.length) {
    assert.equal(args.length, 2, 'Usage: authedapp-composition-check.mjs --against <base-ref>')
    assert.equal(args[0], '--against', 'Expected --against <base-ref>')
    const cwd = fileURLToPath(new URL('../../', import.meta.url))
    // Resolve the ref before using it as an object expression; missing refs fail closed.
    const base = execFileSync('git', ['rev-parse', '--verify', '--end-of-options', args[1] + '^{commit}'], { cwd, encoding: 'utf8' }).trim()
    const previous = execFileSync('git', ['show', base + ':frontend/src/app/AuthedApp.tsx'], { cwd, encoding: 'utf8' })
    const growth = collectGrowthViolations(previous, source)
    assert.equal(growth.length, 0, 'AuthedApp growth violations:\n' + growth.join('\n'))
    console.log('PASS: AuthedApp growth ratchet', JSON.stringify({ before: measureComposition(previous), after: measureComposition(source) }))
  }
}
