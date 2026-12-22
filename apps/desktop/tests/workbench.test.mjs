import assert from 'node:assert/strict'
import { after, test } from 'node:test'
import { createServer } from 'vite'
import { h } from 'vue'
import { renderToString } from 'vue/server-renderer'

// Reuse the application's TypeScript loader in-process, without a listening port.
const vite = await createServer({
  server: { middlewareMode: true, hmr: false, watch: null, ws: false },
  optimizeDeps: { noDiscovery: true }
})
after(() => vite.close())

test('diff numbers restart at each hunk and include literal plus signs', async () => {
  const { codeLines } = await vite.ssrLoadModule('/src/codeLines.ts')
  const patch = [
    'diff --git a/demo b/demo', '--- a/demo', '+++ b/demo',
    '@@ -3,2 +3,3 @@', ' context', '-old', '+new', '+++',
    '@@ -20 +21 @@', '-last', '+end'
  ].join('\n')
  const { added, removed, lines } = codeLines(patch, true, false)
  assert.deepEqual([added, removed], [3, 2])
  assert.deepEqual(lines.map(line => line.old).filter(Boolean), [3, 4, 20])
  assert.deepEqual(lines.map(line => line.num).filter(Boolean), [3, 4, 5, 21])
  assert.equal(codeLines('', true, true).added, 0)
  const file = codeLines('a\r\n\r\nb', false, false)
  assert.deepEqual(file.lines.map(line => line.text), ['a', '', 'b'])
})

test('Markdown preserves empty cells, emphasis and code, and renders HTML as text', async () => {
  const { default: Markdown } = await vite.ssrLoadModule('/src/Markdown.ts')
  const text = [
    '## Notes', '', '> 1. **one**', '> 2. two', '',
    '    **literal**', '', '| A | B |', '|---|---|', '|   | 2 |', '',
    '<img src="file:///example">', '', '![image](file:///example)'
  ].join('\n')
  const html = await renderToString(h(Markdown, { text }))
  assert.match(html, /<h2>Notes<\/h2>/)
  assert.match(html, /<strong>one<\/strong>/)
  assert.match(html, /<pre>\*\*literal\*\*<\/pre>/)
  assert.match(html, /<td><\/td><td>2<\/td>/)
  assert.doesNotMatch(html, /<img/)
})

test('a late preview cannot overwrite a newer selection', async () => {
  const { usePreview } = await vite.ssrLoadModule('/src/usePreview.ts')
  const { load, content, message } = usePreview()
  const slow = Promise.withResolvers()
  const first = load(() => slow.promise)
  await load(async () => 'second')
  slow.resolve('first')
  await first
  assert.equal(content.value, 'second')
  assert.equal(message.value, '')
})

test('session scopes respect path boundaries and history preserves staged selection', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts')
  const root = '/example/shop'
  assert.ok(state.contains(root, root + '/src'))
  assert.ok(!state.contains('/example/sh', root))
  state.current.value = { id: 'demo', roots: [root] }
  state.trees.value = [{
    root, repo: root + '/.git',
    changes: ['未暂存', '已暂存'].map(group => ({ path: 'file', group, status: 'M' }))
  }]
  state.select(state.rows.value[0])
  state.step(1)
  state.browse(root, 'file')
  state.move(false)
  assert.equal(state.where.group, '已暂存')
  state.move(false)
  assert.equal(state.where.group, '未暂存')
})

test('AgentIcon renders bundled real icons and falls back for unknown agents', async () => {
  const { default: AgentIcon } = await vite.ssrLoadModule('/src/AgentIcon.vue')
  for (const agent of ['cursor', 'codex', 'antigravity']) {
    const html = await renderToString(h(AgentIcon, { agent, size: 20 }))
    assert.match(html, /<img\b/)
    assert.match(html, new RegExp(`is-${agent}`))
    if (agent === 'antigravity') assert.match(html, /is-padded/)
  }
  const fallback = await renderToString(h(AgentIcon, { agent: 'other', size: 16 }))
  assert.doesNotMatch(fallback, /<img\b/)
  assert.match(fallback, />O</)
})

test('initial refresh folds linked worktrees even when they hold changes', async t => {
  const root = '/example/repo'
  const linked = '/example/repo-wt'
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  globalThis.window = {
    setTimeout,
    __TAURI__: {
      core: {
        async invoke(_cmd, { input }) {
          if (input.op === 'watch') return false
          return [
            { root, repo: root + '/.git', branch: 'main', linked: false, missing: false, error: '', partial: false, changes: [] },
            { root: linked, repo: root + '/.git', branch: 'feat/wt', linked: true, missing: false, error: '', partial: false, changes: [{ path: 'a.ts', group: '未暂存', status: 'M' }] }
          ]
        }
      }
    }
  }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
    delete globalThis.window
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?fold-test')
  state.current.value = { id: 'demo', name: 'demo', roots: [root, linked], sources: [] }
  state.trees.value = []
  state.folded.clear()
  await state.refresh(true)
  assert.equal(state.folded.has(root + '/.git'), false)
  assert.equal(state.folded.has(linked), true)
})

test('rootLabel hides full paths and disambiguates duplicate folder names', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const { rootLabel } = await vite.ssrLoadModule('/src/workbench.ts?label-test')
  const list = [
    '/example/workspace/app',
    '/example/feature-a/app',
    '/example/unique-pkg'
  ]
  assert.equal(rootLabel('/example/unique-pkg', list), 'unique-pkg')
  assert.equal(rootLabel('/example/workspace/app', list), 'app (workspace)')
  assert.equal(rootLabel('/example/feature-a/app', list), 'app (feature-a)')
})
