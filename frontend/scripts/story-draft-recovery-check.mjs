import assert from 'node:assert/strict'
import { readFile } from 'node:fs/promises'
import ts from 'typescript'
import { chromium } from 'playwright'

const source = await readFile(new URL('../src/features/feed/lib/storyDraftStorage.ts', import.meta.url), 'utf8')
const { outputText } = ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ESNext } })
const browser = await chromium.launch().catch(() => chromium.launch({ channel: 'chrome' }))
try {
  const page = await browser.newPage()
  await page.route('http://localhost:43817/**', route => route.fulfill(
    route.request().url().endsWith('.js')
      ? { contentType: 'application/javascript', body: outputText }
      : { contentType: 'text/html', body: '<title>Story drafts</title>' },
  ))
  await page.goto('http://localhost:43817/')
  const keys = await page.evaluate(async () => {
    const db = await import('/drafts.js')
    const other = await db.saveStoryDraft('1', { kind: 'text', input: { text: 'Other', background: 'berry' } })
    const current = await db.saveStoryDraft('1', {
      kind: 'media', file: new File(['photo'], 'photo.jpg'), editor: {
        scene: { layers: [{ kind: 'text', text: 'Caption' }], strokes: [], filter: 'none' },
        music: { file: new File(['audio'], 'song.mp3'), start: 1, duration: 5 },
      },
    })
    await db.markStorySubmitted(current, true)
    return [other.storageKey, current.storageKey]
  })
  await page.reload()
  const result = await page.evaluate(async ([other, current]) => {
    const db = await import('/drafts.js')
    const draft = await db.loadStoryDraft(current)
    const restored = [await draft.file.text(), draft.editor.scene.layers[0].text, await draft.editor.music.file.text(), draft.unconfirmed]
    await db.deleteStoryDraft(current)
    return { restored, remaining: await db.listStoryDraftKeys('1'), foreign: await db.listStoryDraftKeys('10'), other }
  }, keys)
  assert.deepEqual(result.restored, ['photo', 'Caption', 'audio', true])
  assert.deepEqual(result.remaining, [keys[0]])
  assert.deepEqual(result.foreign, [])
  console.log('PASS: restore editable media after reload and remove only the submitted revision')
} finally { await browser.close() }
