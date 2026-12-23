import assert from 'node:assert/strict'
import { after, test } from 'node:test'
import { readFile } from 'node:fs/promises'
import { createServer } from 'vite'
import { createSSRApp, h } from 'vue'
import { renderToString } from 'vue/server-renderer'

// Reuse the application's TypeScript loader in-process, without a listening port.
const vite = await createServer({
  server: { middlewareMode: true, hmr: false, watch: null, ws: false },
  optimizeDeps: { noDiscovery: true }
})
after(() => vite.close())

test('workspace filters combine search, directory count and origin without changing selection', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?workspace-filter')
  const saved = { id: 'saved', name: 'Store', roots: ['/app', '/docs'], sources: ['已保存'] }
  const recent = { id: 'recent', name: 'Notes', roots: ['/notes'], sources: ['Cursor'] }
  const older = { id: 'older', name: 'Shop', roots: ['/app', '/api'], sources: ['Cursor'] }
  state.saved.value = [saved]
  state.detected.value = [recent, older]
  state.current.value = recent
  const visible = () => state.visibleWorkspaces.value.map(w => w.id)
  assert.deepEqual(visible(), ['saved', 'recent', 'older'])
  state.directoryFilter.value = '多目录'
  assert.deepEqual(visible(), ['saved', 'older'])
  state.sourceFilter.value = '已保存'
  assert.deepEqual(visible(), ['saved'])
  state.search.value = ' /API '
  assert.deepEqual(visible(), [])
  state.clearWorkspaceFilters()
  assert.deepEqual(visible(), ['older'])
  state.search.value = 'cursor'
  state.sourceFilter.value = '自动发现'
  state.directoryFilter.value = '单目录'
  assert.deepEqual(visible(), ['recent'])
  assert.equal(state.current.value, recent)
})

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

test('session identity and status components share one presentation across lists and feed', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const { default: AgentIdentity } = await vite.ssrLoadModule('/src/AgentIdentity.vue')
  const { default: AgentIcon } = await vite.ssrLoadModule('/src/AgentIcon.vue')
  const { default: RunStatus } = await vite.ssrLoadModule('/src/RunStatus.vue')
  const app = createSSRApp({ render: () => h('div', [
    h(AgentIdentity, { agent: 'cursor', size: 15 }, () => h(RunStatus, { status: 'completed' })),
    h(AgentIdentity, { agent: 'codex', size: 16, showName: true }, () => h(RunStatus, { status: 'running' }))
  ]) })
  app.component('AgentIcon', AgentIcon)
  const html = await renderToString(app)
  assert.equal((html.match(/agent-identity/g) || []).length, 2)
  assert.match(html, /title="Cursor"[^>]*aria-label="Cursor"/)
  assert.match(html, /is-header/)
  assert.match(html, /<span class="agent-name">Codex<\/span>/)
  assert.equal((html.match(/run-loading/g) || []).length, 1)
  assert.match(html, /data-status="completed">已完成/)
})

test('message feed groups consecutive turns and keeps one identity header per agent block', async () => {
  const { groupFeed } = await vite.ssrLoadModule('/src/feed.ts')
  const messages = [
    { role: 'user', text: '第一问' },
    { role: 'assistant', text: '进度一' },
    { role: 'assistant', text: '进度二' },
    { role: 'user', text: '第二问' },
    { role: 'assistant', text: '回答' }
  ]
  assert.deepEqual(groupFeed([]), [])
  assert.deepEqual(groupFeed(messages), [
    { role: 'user', messages: [messages[0]] },
    { role: 'agent', messages: [messages[1], messages[2]] },
    { role: 'user', messages: [messages[3]] },
    { role: 'agent', messages: [messages[4]] }
  ])
  assert.deepEqual(groupFeed(messages, { prompt: '第三问', text: '正在输出' }), [
    { role: 'user', messages: [messages[0]] },
    { role: 'agent', messages: [messages[1], messages[2]] },
    { role: 'user', messages: [messages[3]] },
    { role: 'agent', messages: [messages[4]] },
    { role: 'user', messages: [{ role: 'user', text: '第三问' }] },
    { role: 'agent', messages: [{ role: 'agent', text: '正在输出' }], live: true }
  ])
  assert.deepEqual(groupFeed([messages[4]], { prompt: '回答', text: '' }), [
    { role: 'agent', messages: [messages[4]] },
    { role: 'agent', messages: [{ role: 'agent', text: '' }], live: true }
  ])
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

test('visibleWorkspaces sorts by activity by default and persists manual reordering', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?sort-test')
  state.saved.value = [
    { id: 's1', name: 'saved-old', roots: ['/example/old'], sources: ['已保存'] }
  ]
  state.detected.value = [
    { id: 'd1', name: 'det-mid', roots: ['/example/mid'], sources: ['Codex 项目'], activity: '2026-12-20T00:00:00Z' },
    { id: 'd2', name: 'det-new', roots: ['/example/new'], sources: ['Cursor 工作区'], activity: '2026-12-22T00:00:00Z' },
    { id: 'd3', name: 'det-old', roots: ['/example/old'], sources: ['Codex 项目'], activity: '2026-12-21T00:00:00Z' }
  ]
  state.prefs.workspaceSort = 'activity'
  state.prefs.workspaceOrder = []
  assert.deepEqual(state.visibleWorkspaces.value.map(w => w.id), ['d2', 's1', 'd3', 'd1'])
  state.setWorkspaceSort('manual')
  assert.deepEqual(state.prefs.workspaceOrder, ['d2', 's1', 'd3', 'd1'])
  state.moveWorkspace('d1', 'd2', false)
  assert.deepEqual(state.visibleWorkspaces.value.map(w => w.id), ['d1', 'd2', 's1', 'd3'])
})

test('spaces persist one membership, independent order and live activity without switching selection', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  let times = { a: '2026-01-01', b: '2026-01-02' }
  globalThis.window = { __TAURI__: { core: { invoke: async (_, { input }) => {
    assert.equal(input.op, 'activity')
    return {activity: times, statuses: []}
  } } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
    delete globalThis.window
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?space-test')
  state.detected.value = ['a', 'b', 'c'].map(id => ({
    id, name: id, roots: ['/' + id], sources: [], activity: '2026-02-03'
  }))
  state.current.value = state.detected.value[2]
  const groups = () => state.visibleSpaces.value.map(group => group.items.map(item => item.id))
  await state.refreshActivity()
  assert.deepEqual(groups(), [['b', 'a', 'c']])
  state.saveSpace('one', 'One', ['a', 'b'])
  assert.deepEqual(groups(), [['b', 'a'], ['c']])
  times = { ...times, a: '2026-02-04' }
  await state.refreshActivity()
  assert.deepEqual(groups(), [['a', 'b'], ['c']])
  assert.equal(state.current.value.id, 'c')
  state.moveWorkspace('b', 'a')
  assert.equal(state.visibleSpaces.value[0].sort, 'manual')
  assert.equal(state.prefs.workspaceSort, 'activity')
  state.moveWorkspace('b', 'c')
  state.moveSpace('one', 1)
  assert.deepEqual(groups(), [['c'], ['b', 'a']])
  state.saveSpace('one', 'Renamed', ['a', 'b'])
  const snapshot = JSON.stringify(state.prefs)
  state.removeSpace('one')
  assert.deepEqual(groups(), [['a', 'b', 'c']])
  Object.assign(state.prefs, JSON.parse(snapshot))
  assert.equal(state.prefs.spaces[1].name, 'Renamed')
  assert.deepEqual(groups(), [['c'], ['b', 'a']])
  state.saveSpace('two', 'Two', ['b'])
  assert.deepEqual(groups(), [['b'], ['c'], ['a']])
  state.removeSpace('two')
  assert.deepEqual(groups(), [['b', 'c'], ['a']])
})

test('workspace aliases survive rediscovery and stay local to each ID', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?rename')
  const original = { id: 'native', name: 'Original', roots: ['/one', '/two'], sources: ['Cursor'] }
  const saved = { ...original, id: 'saved', sources: ['已保存'] }
  state.saved.value = [saved]
  state.detected.value = [original]
  state.current.value = saved
  state.renameWorkspace(original)
  state.renaming.value.name = '  Local name  '
  state.saveWorkspaceName()
  state.detected.value = [{ ...original }]
  assert.equal(state.workspaceName(state.detected.value[0]), 'Local name')
  assert.equal(state.workspaceName(state.current.value), 'Original')
  assert.equal(original.name, 'Original')
  assert.equal(state.workspaces.value.length, 2)
  state.search.value = 'local name'
  assert.deepEqual(state.visibleWorkspaces.value.map(w => w.id), ['native'])
  state.search.value = 'original'
  assert.equal(state.visibleWorkspaces.value.length, 2)
  state.renameWorkspace(original)
  state.renaming.value.name = original.name
  state.saveWorkspaceName()
  assert.deepEqual(state.prefs.workspaceNames, {})
})

test('dropping a workspace or space switches only the affected group to manual order', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?drop-test')
  state.detected.value = ['a', 'b', 'c', 'd'].map(id => ({
    id, name: id, roots: ['/' + id], sources: []
  }))
  const groups = () => state.visibleSpaces.value.map(group => group.items.map(item => item.id))
  state.prefs.workspaceOrder = ['d', 'b', 'c', 'a']
  state.moveWorkspace('b', 'a', true)
  state.moveWorkspace('a', 'a')
  assert.equal(state.prefs.workspaceSort, 'activity')
  state.moveWorkspace('d', 'a')
  assert.equal(state.prefs.workspaceSort, 'manual')
  assert.deepEqual(groups(), [['d', 'a', 'b', 'c']])

  state.setWorkspaceSort('activity')
  state.saveSpace('team', 'Team', ['a', 'b'])
  state.moveSpace('team', 0, true)
  assert.equal(state.visibleSpaces.value[0].sort, 'activity')
  state.moveSpace('team', 1, true)
  assert.deepEqual(groups(), [['c', 'd'], ['a', 'b']])
  assert.deepEqual(state.visibleSpaces.value.map(group => group.sort), ['activity', 'manual'])

  state.moveWorkspace('a', 'c', true, state.defaultSpace)
  assert.deepEqual(groups(), [['c', 'a', 'd'], ['b']])
  assert.equal(state.prefs.workspaceSort, 'manual')
  state.saveSpace('empty', 'Empty', [])
  state.moveWorkspace('b', '', false, 'empty')
  assert.deepEqual(groups(), [['b'], ['c', 'a', 'd'], []])
  assert.equal(state.visibleSpaces.value[0].sort, 'manual')
})

test('live runs are deduplicated, expire and follow the nearest shared workspace root', async t => {
  globalThis.matchMedia = () => ({matches:false})
  globalThis.document = {documentElement:{dataset:{},style:{setProperty(){}}}}
  globalThis.window = {setTimeout:()=>0}
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
    delete globalThis.window
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?runs')
  state.detected.value = [
    {id:'parent',roots:['/projects']}, {id:'one',roots:['/projects/demo','/docs']},
    {id:'two',roots:['/projects/demo']}
  ]
  const time = Date.now()
  const event = {agent:'codex',nativeID:'sample',roots:['/projects/demo/src','/docs'],time,status:'running'}
  state.updateRun(event)
  state.updateRun({...event, status:'waitingApproval', time:time+1})
  state.updateRun(event)
  assert.equal(state.workspaceRuns.value.size,2)
  assert.deepEqual(state.workspaceRuns.value.get('one'),{count:1,waiting:true})
  assert.equal(state.sessionRunCount.value,0)
  state.current.value = state.detected.value[1]
  assert.equal(state.sessionRunCount.value,1)
  state.current.value = state.detected.value[2]
  assert.equal(state.sessionRunCount.value,1)
  state.updateRun({...event, status:'completed', time:time+2})
  assert.equal(state.workspaceRuns.value.size,0)
  assert.equal(state.sessionRunCount.value,0)
  state.updateRun({...event,nativeID:'other'})
  state.expireRuns(time+901000)
  assert.equal(state.runs.size,0)
})

test('change files form a directory tree and keep multiple worktree states distinct', async t => {
  const { changeTree, changeFolders } = await vite.ssrLoadModule('/src/changeTree.ts')
  const tree = (root, changes) => ({root, repo: root + '/.git', branch: 'main', linked: false,
    missing: false, error: '', partial: false, changes})
  const rows = [
    tree('/example/repo', [
      {path: 'docs/architecture/architecture.md', group: '未暂存', status: 'M'},
      {path: 'package.json', group: '未暂存', status: 'M'},
      {path: 'docs/architecture/architecture.md', group: '已暂存', status: 'M'}
    ]),
    { ...tree('/example/repo-wt', [{path: 'docs/architecture/architecture.md', group: '未暂存', status: 'M'}]), linked: true }
  ].flatMap(item => item.changes.map(change => ({tree: item, change})))
  const nodes = changeTree(rows)
  assert.deepEqual(nodes.map(node => [node.type, node.name]), [['folder','docs'], ['file','package.json']])
  const docs = nodes[0]
  assert.equal(docs.path, 'docs')
  assert.deepEqual(docs.children.map(node => [node.type,node.name]), [['folder','architecture']])
  const files = docs.children[0].children
  assert.equal(files.length, 1)
  assert.equal(files[0].name, 'architecture.md')
  assert.equal(files[0].rows.length, 3)
  assert.equal(new Set(files.flatMap(node => node.rows.map(row => row.tree.root))).size, 2)
  assert.deepEqual(changeFolders(rows), ['docs','docs/architecture'])
})

test('selection unfolds every ancestor in the default change tree', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?change-tree')
  const root = '/example/repo'
  const change = {path: 'docs/architecture/architecture.md', group: '已暂存', status: 'M'}
  state.current.value = {id:'demo', roots:[root]}
  state.trees.value = [{root, repo:root+'/.git', branch:'main', linked:false,
    missing:false, error:'', partial:false, changes:[change]}]
  state.folded.clear()
  assert.equal(state.prefs.changeView, 'tree')
  for (const path of [root+':已暂存:docs',root+':已暂存:docs/architecture',root,root+'/.git']) state.folded.add(path)
  state.select(state.rows.value[0])
  assert.equal(state.folded.has(root+':已暂存:docs'), false)
  assert.equal(state.folded.has(root+':已暂存:docs/architecture'), false)
  state.prefs.changeView = 'flat'
  assert.equal(state.folded.has(root), false)
})

test('one status button toggles change views and tree indentation stays proportional to depth', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = { documentElement: { dataset: {}, style: { setProperty() {} } } }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?change-view')
  const { treeIndent } = await vite.ssrLoadModule('/src/changeTree.ts')
  assert.equal(state.prefs.changeView, 'tree')
  state.toggleChangeView()
  assert.equal(state.prefs.changeView, 'flat')
  state.toggleChangeView()
  assert.equal(state.prefs.changeView, 'tree')
  assert.equal(treeIndent(0), '6px')
  assert.equal(treeIndent(3, 12), '48px')
  assert.equal(treeIndent(8, 12), '98px')
})

test('change view replaces only files inside state panels and preserves outer sections', async t => {
  globalThis.matchMedia = () => ({ matches: false })
  globalThis.document = {
    documentElement: { dataset: {}, style: { setProperty() {} } },
    querySelector: () => null
  }
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts')
  const { default: Changes } = await vite.ssrLoadModule('/src/Changes.vue')
  const { default: Icon } = await vite.ssrLoadModule('/src/Icon.vue')
  const root = '/example/repo'
  state.current.value = {id:'demo', roots:[root]}
  state.trees.value = [{root, repo:root+'/.git', branch:'main', linked:false,
    missing:false, error:'', partial:false, changes:[
      {path:'docs/architecture/architecture.md', group:'未暂存', status:'M'},
      {path:'package.json', group:'未暂存', status:'M'}
    ]}]
  state.folded.clear()
  const render = async () => {
    const app = createSSRApp({ render: () => h(Changes) })
    app.component('Icon', Icon)
    return renderToString(app)
  }
  state.prefs.changeView = 'tree'
  const tree = await render()
  for (const text of ['全部目录','repo','当前','main','未暂存','docs','architecture.md','package.json']) {
    assert.match(tree, new RegExp(text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')))
  }
  assert.match(tree, /tree-folder/)
  assert.doesNotMatch(tree, /file-dir/)
  state.prefs.changeView = 'flat'
  const flat = await render()
  for (const text of ['全部目录','repo','当前','main','未暂存','architecture.md','package.json']) {
    assert.match(flat, new RegExp(text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')))
  }
  assert.match(flat, /file-dir/)
  assert.doesNotMatch(flat, /tree-folder/)
})

test('icon buttons and groups share one set of sizing and spacing tokens', async () => {
  const css = await readFile(new URL('../src/style.css', import.meta.url), 'utf8')
  for (const token of ['--icon-btn-w', '--icon-btn-h', '--icon-group-gap', '--icon-group-gap-loose']) {
    assert.match(css, new RegExp(`${token}:`))
  }
  assert.match(css, /\.icon-btn\s*\{[^}]*width:\s*var\(--icon-btn-w\)[^}]*height:\s*var\(--icon-btn-h\)/s)
  assert.match(css, /\.icon-bar\s*\{[^}]*gap:\s*var\(--icon-group-gap\)/s)
  assert.doesNotMatch(css, /\.head-icon-btn\s*\+\s*\.head-icon-btn[^{]*margin-left:\s*-\d/)
  const sources = ['App.vue', 'Changes.vue', 'Preview.vue', 'WorkspaceView.vue']
    .map(file => readFile(new URL(`../src/${file}`, import.meta.url), 'utf8'))
  for (const source of await Promise.all(sources)) assert.match(source, /icon-bar/)
  const app = await readFile(new URL('../src/App.vue', import.meta.url), 'utf8')
  assert.match(app, /class="footer-btn"[\s\S]*?<Icon name="gear"\/>设置/)
  assert.match(css, /\.footer-btn\s*\{[^}]*gap:\s*8px/s)
  const { default: RunStatus } = await vite.ssrLoadModule('/src/RunStatus.vue')
  const loading = await renderToString(h(RunStatus, {status:'running'}))
  assert.match(loading, /class="run-loading"/)
  assert.match(css, /\.session-item\.is-active \.run-loading\s*\{[^}]*border-top-color:\s*var\(--selected-fg\)/s)
  assert.doesNotMatch(css, /\.session-item\.is-active \.run-loading\s*\{[^}]*background:\s*var\(--accent\)/s)
})

test('late events cannot resurrect a finished turn or clear the next turn, roots recover without cwd', async t => {
  globalThis.matchMedia = () => ({matches:false})
  globalThis.document = {documentElement:{dataset:{},style:{setProperty(){}}}}
  globalThis.window = {setTimeout:()=>0}
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
    delete globalThis.window
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts?lifecycle')
  const time = Date.now()
  const base = {nativeID:'test',agent:'codex',roots:[],turn:'a',time,status:'running'}
  const key = state.runKey(base)
  state.detected.value = [{id:'demo',roots:['/app']}]
  state.current.value = state.detected.value[0]
  state.updateRun(base)
  assert.equal(state.sessionRunCount.value,0)
  state.registerSessions([{...base,roots:['/app/src']}])
  assert.equal(state.sessionRunCount.value,1)
  state.updateRun({...base,status:'waitingInput',time:time+1})
  state.updateRun({...base,time:time+2},true)
  assert.equal(state.runs.get(key).status,'waitingInput')
  state.updateRun({...base,status:'completed',time:time+3})
  state.updateRun({...base,time:time+4})
  assert.equal(state.sessionRunCount.value,0)
  state.updateRun({...base,turn:'b',time:time+5})
  state.updateRun({...base,status:'interrupted',time:time+6})
  state.updateRun({...base,time:time+7})
  assert.equal(state.runs.get(key).turn,'b')
  assert.equal(state.sessionRunCount.value,1)
  state.updateRun({...base,turn:'b',status:'completed',time:time+8})
  state.expireRuns(time+121000)
  assert.equal(state.runs.size,0)
})
