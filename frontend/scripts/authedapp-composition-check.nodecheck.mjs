import assert from 'node:assert/strict'
import { test } from 'node:test'
import { collectCompositionViolations, collectGrowthViolations, measureComposition } from './authedapp-composition-check.mjs'

test('allows composition wiring and ignores comments and JSX strings', () => {
  assert.deepEqual(collectCompositionViolations(`
    // apiFetch('/api/posts')
    const data = useFeedData({ request: apiFetch });
    const text = 'localStorage';
    return <Page request={apiFetch} data={data} />;
  `), [])
})
test('rejects direct network, browser storage and raw lifecycle effects', () => {
  const violations = collectCompositionViolations(`
    apiFetch('/api/posts');
    window.fetch('/api/posts');
    localStorage.getItem('draft');
    React.useEffect(() => {}, []);
  `)
  assert.equal(violations.length, 4)
})
test('rejects aliased effect imports', () => {
  assert.equal(collectCompositionViolations(`
    import { useEffect as effect } from 'react';
    effect(() => {}, []);
  `).length, 1)
})

test('relative ratchet allows identical or reduced composition', () => {
  const before = 'function App() {\n const data = useFeature();\n return <View data={data} />;\n}'
  assert.deepEqual(collectGrowthViolations(before, before), [])
  assert.deepEqual(collectGrowthViolations(before, 'function App() { return <View />; }'), [])
})
test('rejects expanded wiring even when packed onto a single line', () => {
  const before = 'function App() { return <View />; }'
  const after = 'function App() { const data = useFeature(); return <View data={data} />; }'
  assert(collectGrowthViolations(before, after).some(message => message.startsWith('syntaxNodes:')))
})
test('rejects additional local state including aliased and member-access hooks', () => {
  const before = 'function App() { return <View />; }'
  const after = "import {useState as state} from 'react'; function App() { state(0); React.useRef(null); useScopedState('visit', null); return <View />; }"
  assert.equal(measureComposition(after).localStateSites, 3)
  assert(collectGrowthViolations(before, after).some(message => message.startsWith('localStateSites:')))
})
test('reports physical source growth independently of syntax complexity', () => {
  const before = 'function App() { return <View />; }'
  const after = 'function App() {\n  return <View />;\n}'
  assert.equal(measureComposition(before).syntaxNodes, measureComposition(after).syntaxNodes)
  assert(collectGrowthViolations(before, after).some(message => message.startsWith('lines:')))
})
