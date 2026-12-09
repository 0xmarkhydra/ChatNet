import assert from 'node:assert/strict'
import { test } from 'node:test'
import { collectCompositionViolations } from './authedapp-composition-check.mjs'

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
