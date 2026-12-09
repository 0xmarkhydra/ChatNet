import assert from 'node:assert/strict'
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
if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const source = fs.readFileSync(new URL('../src/app/AuthedApp.tsx', import.meta.url), 'utf8')
  const violations = collectCompositionViolations(source)
  assert.equal(violations.length, 0, 'AuthedApp composition violations:\n' + violations.join('\n'))
  console.log('PASS: AuthedApp has no direct network/storage I/O or raw effects')
}
