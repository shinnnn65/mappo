import assert from 'node:assert/strict'
import { after, test } from 'node:test'
import { access, readFile } from 'node:fs/promises'
import { createServer } from 'vite'
import { createRenderer, createSSRApp, h, shallowRef } from 'vue'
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
  for (const agent of ['cursor', 'codex', 'antigravity', 'dsh']) {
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

test('native sessions show one loader before and during the assistant reply', async () => {
  const { default: Feed } = await vite.ssrLoadModule('/src/ConversationFeed.vue')
  for (const agent of ['cursor','antigravity','codex']) {
    const messages = [{id:'q',role:'user',text:'hello'}]
    for (const status of ['running','running','completed']) {
      const html = await renderToString(h(Feed, {agent,content:{},messages,live:false,status}))
      assert.equal((html.match(/run-loading/g) || []).length, status === 'running' ? 1 : 0)
      if (messages.length === 1) messages.push({id:'a',role:'assistant',text:'reply'})
    }
  }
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
  assert.equal(groupFeed([{...messages[1], turn:'a'}, {...messages[2], turn:'b'}]).length,2)
  assert.equal(groupFeed([messages[0], messages[0]]).length,2)
})

test('stream reconciles only this turn with persisted progress, even after switching sessions', async () => {
  const { reconcile, groupFeed } = await vite.ssrLoadModule('/src/feed.ts')
  const history = [
    {id:'1', role:'user', text:'再试一次', turn:'old'},
    {id:'2', role:'assistant', text:'再试一次', turn:'old'}
  ]
  const live = {prompt:'再试一次', turn:'now', after:'2', replies:new Map([
    ['a',{text:'进度一'}], ['b',{text:'进度二'}]
  ])}
  const expected = ['再试一次','再试一次','再试一次','进度一','进度二']
  const merged = () => reconcile(history, live)
  assert.deepEqual(merged().map(m=>m.text), expected)
  history.push({id:'3',role:'user',text:'再试一次'}, {id:'4',role:'assistant',text:'进度一'})
  assert.deepEqual(merged().map(m=>m.text), expected)
  assert.equal(groupFeed(merged()).length,4)
  history[2].turn = 'now'
  history[3].item = 'a'
  live.replies.get('a').text = '进度一（校正）'
  assert.deepEqual(merged().slice(-2).map(m=>m.text), ['进度一（校正）','进度二'])
  history.push({id:'5',role:'assistant',text:'进度二',item:'b',turn:'now'})
  assert.equal(merged().length,5)
  history.push({id:'6',role:'user',text:'再试一次',turn:'next'})
  assert.equal(merged().length,6)
})

test('append replay is idempotent and snapshot rotation replaces the old window', async () => {
  const { mergeWindow } = await vite.ssrLoadModule('/src/feed.ts')
  const before = {cursor:'1',summary:'s',messages:[{id:'a',role:'user',text:'same'}]}
  const delta = {append:true,cursor:'2',messages:[{id:'b',role:'user',text:'same'}]}
  const next = mergeWindow(before, delta)
  assert.equal(next.messages.length,2)
  assert.equal(mergeWindow(next,delta).messages.length,2)
  assert.equal(mergeWindow(next,before),before)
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
  assert.equal(treeIndent(0), '20px')
  assert.equal(treeIndent(3, 12), '62px')
  assert.equal(treeIndent(8, 12), '112px')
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
  assert.doesNotMatch(tree, /class="[^"]*\bbranch-row\b/)
  assert.doesNotMatch(tree, /wt-warn/)
  assert.match(tree, /tree-folder/)
  assert.doesNotMatch(tree, /file-dir/)
  assert.match(tree, /data-icon="folder_type_docs_opened\.svg"/)
  assert.match(tree, /data-icon="file_type_markdown\.svg"/)
  assert.match(tree, /data-icon="file_type_npm\.svg"/)
  assert.match(tree, /class="change-nodes tree-guides"/)
  assert.match(tree, /--guide-x:26px/)
  assert.match(tree, /--guide-x:36px/)
  state.prefs.changeView = 'flat'
  const flat = await render()
  for (const text of ['全部目录','repo','当前','main','未暂存','architecture.md','package.json']) {
    assert.match(flat, new RegExp(text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')))
  }
  assert.match(flat, /file-dir/)
  assert.doesNotMatch(flat, /tree-folder/)
  assert.doesNotMatch(flat, /tree-guides/)
  assert.match(flat, /data-icon="file_type_markdown\.svg"/)
  assert.match(flat, /data-icon="file_type_npm\.svg"/)
  state.trees.value = [{root, repo:root+'/.git', branch:'main', linked:false,
    missing:false, error:'', partial:true, changes:[
      {path:'docs/architecture/architecture.md', group:'未暂存', status:'M'}
    ]}]
  const partial = await render()
  assert.match(partial, /class="repo-head"/)
  assert.match(partial, /class="row-warn"/)
  assert.match(partial, /部分结果/)
  assert.match(partial, /aria-label="重试"/)
  assert.doesNotMatch(partial, /class="[^"]*\bbranch-row\b/)
  assert.doesNotMatch(partial, /wt-warn/)
})

test('repos with worktrees keep separate current and linked branch rows with inline warnings', async t => {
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
  const worktree = '/example/worktree'
  state.current.value = {id:'demo', roots:[root]}
  state.trees.value = [
    {root, repo:root+'/.git', branch:'main', linked:false, missing:false, error:'',
      partial:true, changes:[{path:'README.md', group:'未暂存', status:'M'}]},
    {root:worktree, repo:root+'/.git', branch:'feature/icons', linked:true, missing:false,
      error:'', partial:true, changes:[{path:'icon.svg', group:'未跟踪', status:'?'}]}
  ]
  state.folded.clear()
  const app = createSSRApp({ render: () => h(Changes) })
  app.component('Icon', Icon)
  const html = await renderToString(app)
  assert.equal((html.match(/class="[^"]*\bbranch-row\b/g) || []).length, 2)
  assert.match(html, /当前/)
  assert.match(html, /工作树/)
  assert.match(html, /部分结果/)
  assert.match(html, /aria-label="重试"/)
  assert.match(html, /class="row-actions push"/)
  assert.doesNotMatch(html, /wt-warn/)
})

test('file tree and change tree draw vertical indent guides per expanded subtree', async () => {
  const css = await readFile(new URL('../src/style.css', import.meta.url), 'utf8')
  assert.match(css, /\.change-nodes\s*\{[^}]*display:\s*flex[^}]*gap:\s*1px/s)
  assert.match(css, /\.tree-guides\s*\{[^}]*position:\s*relative/s)
  assert.match(css, /\.tree-guides::before\s*\{[^}]*left:\s*var\(--guide-x\)[^}]*width:\s*1px/s)
  assert.match(css, /\.tree-guides::before\s*\{[^}]*background:\s*var\(--line\)/s)
  const fileTree = await readFile(new URL('../src/FileTree.vue', import.meta.url), 'utf8')
  assert.match(fileTree, /'tree-guides':\s*depth > 0/)
  assert.match(fileTree, /--guide-x/)
  assert.match(fileTree, /depth\*14\+1/)
  const changeNodes = await readFile(new URL('../src/ChangeNodes.vue', import.meta.url), 'utf8')
  assert.match(changeNodes, /class="change-nodes"/)
  assert.match(changeNodes, /'tree-guides':\s*\(depth\|\|0\) > 0/)
  assert.match(changeNodes, /--guide-x/)
  assert.match(changeNodes, /\(depth\|\|0\)\*10\+16/)
})

test('change status groups stay flat and branch rows use a full-width header background', async () => {
  const css = await readFile(new URL('../src/style.css', import.meta.url), 'utf8')
  assert.match(css, /\.wt-changes\s*\{[^}]*padding:\s*0 4px 6px/s)
  assert.match(css, /\.group\s*\{[^}]*padding:\s*4px 8px/s)
  assert.match(css, /\.group\s*\{[^}]*background:\s*transparent/s)
  assert.doesNotMatch(css, /\.group\s*\{[^}]*background:\s*color-mix/s)
  assert.match(css, /\.branch-row\s*\{[^}]*width:\s*100%[^}]*background:\s*color-mix\(in srgb, var\(--repo-head-bg\) 68%, transparent\)/s)
  assert.match(css, /\.branch-row\.is-collapsible:hover\s*\{[^}]*background:\s*color-mix\(in srgb, var\(--hover\), var\(--repo-head-bg\)/s)
  assert.match(css, /\.repo-main\s*\{[^}]*justify-content:\s*flex-start/s)
  assert.match(css, /\.branch-main\s*\{[^}]*justify-content:\s*flex-start/s)
  assert.match(css, /\.group:hover\s*\{[^}]*background:\s*var\(--hover\)/s)
  const { treeIndent } = await vite.ssrLoadModule('/src/changeTree.ts')
  assert.equal(treeIndent(0), '20px')
})

test('file icons follow vscode-icons names, extensions, folders and themes', async () => {
  const { resolveFileIcon } = await vite.ssrLoadModule('/src/fileIcons.ts')
  assert.equal(resolveFileIcon('package.json'), 'file_type_npm.svg')
  assert.equal(resolveFileIcon('data.json'), 'file_type_json.svg')
  assert.equal(resolveFileIcon('data.json', { light: true }), 'file_type_light_json.svg')
  assert.equal(resolveFileIcon('src/vitest.config.ts'), 'file_type_vitest.svg')
  assert.equal(resolveFileIcon('src/index.test.ts'), 'file_type_testts.svg')
  assert.equal(resolveFileIcon('Dockerfile'), 'file_type_docker.svg')
  assert.equal(resolveFileIcon('Makefile'), 'file_type_gnu.svg')
  assert.equal(resolveFileIcon('src/App.vue'), 'file_type_vue.svg')
  assert.equal(resolveFileIcon('meson.build'), 'file_type_meson.svg')
  assert.equal(resolveFileIcon('src/app.kt'), 'file_type_kotlin.svg')
  assert.equal(resolveFileIcon('src/Widget.jsx'), 'file_type_reactjs.svg')
  assert.equal(resolveFileIcon('src/main.rs'), 'file_type_rust.svg')
  assert.equal(resolveFileIcon('src/main.rs', { light: true }), 'file_type_light_rust.svg')
  assert.equal(resolveFileIcon('data.jsonc', { light: true }), 'file_type_light_json.svg')
  assert.equal(resolveFileIcon('unknown.xyz'), 'default_file.svg')
  assert.equal(resolveFileIcon('src', { directory: true }), 'folder_type_src.svg')
  assert.equal(resolveFileIcon('src', { directory: true, expanded: true }), 'folder_type_src_opened.svg')
  assert.equal(resolveFileIcon('unmapped', { directory: true, expanded: true }), 'default_folder_opened.svg')
})

test('generated file icon map references bundled SVG assets', async () => {
  const map = JSON.parse(await readFile(new URL('../src/generated/vscode-file-icons.json', import.meta.url), 'utf8'))
  const names = new Set([map.file, map.folder, map.folderExpanded])
  for (const key of ['fileNames', 'extensions', 'extensions2', 'light']) {
    for (const file of Object.values(map[key])) names.add(file)
  }
  for (const pair of Object.values(map.folders)) for (const file of pair) names.add(file)
  for (const file of names) await access(new URL(`../public/file-icons/${file}`, import.meta.url))
  assert.ok(names.size > 1000)
})

test('file tree and change views share the file icon component', async () => {
  for (const file of ['FileTree.vue', 'ChangeNodes.vue', 'Changes.vue']) {
    const source = await readFile(new URL(`../src/${file}`, import.meta.url), 'utf8')
    assert.match(source, /import FileIcon from '\.\/FileIcon\.vue'/)
    assert.match(source, /<FileIcon/)
  }
})

test('icon buttons and groups share one set of sizing and spacing tokens', async () => {
  const css = await readFile(new URL('../src/style.css', import.meta.url), 'utf8')
  for (const token of ['--icon-btn-w', '--icon-btn-h', '--icon-group-gap', '--icon-group-gap-loose']) {
    assert.match(css, new RegExp(`${token}:`))
  }
  assert.match(css, /\.icon-btn\s*\{[^}]*width:\s*var\(--icon-btn-w\)[^}]*height:\s*var\(--icon-btn-h\)/s)
  assert.match(css, /\.icon-bar\s*\{[^}]*gap:\s*var\(--icon-group-gap\)/s)
  assert.doesNotMatch(css, /\.head-icon-btn\s*\+\s*\.head-icon-btn[^{]*margin-left:\s*-\d/)
  const sources = ['App.vue', 'Changes.vue', 'Preview.vue', 'SessionList.vue', 'Sessions.vue', 'WorkspaceView.vue']
    .map(file => readFile(new URL(`../src/${file}`, import.meta.url), 'utf8'))
  for (const source of await Promise.all(sources)) assert.match(source, /icon-bar/)
  const app = await readFile(new URL('../src/App.vue', import.meta.url), 'utf8')
  assert.match(app, /class="footer-btn"[\s\S]*?<Icon name="gear"\/>设置/)
  assert.match(css, /\.footer-btn\s*\{[^}]*gap:\s*8px/s)
  const icons = await readFile(new URL('../src/Icon.vue', import.meta.url), 'utf8')
  const gear = icons.match(/name === 'gear'([\s\S]*?)\/svg>/)?.[0] ?? ''
  assert.match(gear, /<circle[^>]*r="2\.3"/)
  assert.match(gear, /L11\.44 2\.74/)
  assert.doesNotMatch(gear, /M10 3v1\.8/)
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

test('session header owns context actions while the composer stays input-only', async () => {
  const sessions = await readFile(new URL('../src/Sessions.vue', import.meta.url), 'utf8')
  const menu = await readFile(new URL('../src/menu.ts', import.meta.url), 'utf8')
  const popup = await readFile(new URL('../src/PopupMenu.vue', import.meta.url), 'utf8')
  const css = await readFile(new URL('../src/style.css', import.meta.url), 'utf8')
  const composer = await readFile(new URL('../src/ChatComposer.vue', import.meta.url), 'utf8')
  const header = sessions.indexOf('class="detail-head stacked"')
  assert.ok(header >= 0)
  assert.ok(sessions.indexOf('label="复制上下文"') > header)
  assert.doesNotMatch(sessions, /label="交给其他应用"|icon="handoff"|data-tip|icon-menu-btn/)
  assert.match(sessions, /aria-haspopup="menu"/)
  assert.match(sessions, /title:'复制上下文'/)
  assert.match(sessions, /separator/)
  assert.match(sessions, /复制并打开 /)
  assert.match(menu, /export const separator/)
  assert.match(popup, /v-if="action.separator" class="popup-separator"/)
  assert.match(css, /\.popup-separator\s*\{[^}]*background:\s*var\(--line-strong\)/s)
  assert.doesNotMatch(css, /\.detail-head \[data-tip\]/)
  assert.doesNotMatch(composer, /label="复制上下文"|label="交给其他应用"/)
  assert.match(composer, /<form class="draft-box"/)
  const { default: PopupMenu } = await vite.ssrLoadModule('/src/PopupMenu.vue')
  const { separator } = await vite.ssrLoadModule('/src/menu.ts')
  const { default: Icon } = await vite.ssrLoadModule('/src/Icon.vue')
  const app = createSSRApp({ render: () => h(PopupMenu, {actions:[
    {title:'复制上下文',run:()=>{}}, separator, {title:'复制并打开 Codex',run:()=>{}}
  ]}) })
  app.component('Icon', Icon)
  const html = await renderToString(app)
  assert.match(html, /复制上下文/)
  assert.match(html, /复制并打开 Codex/)
  assert.equal(html.match(/class="popup-separator"/g)?.length, 1)
})

test('composer is capability gated and emits only turn actions', async () => {
  const { capabilities } = await vite.ssrLoadModule('/src/feed.ts')
  const { default: Composer } = await vite.ssrLoadModule('/src/ChatComposer.vue')
  const { default: Icon } = await vite.ssrLoadModule('/src/Icon.vue')
  const session = {agent:'codex',nativeID:'00000000-0000-4000-8000-000000000001',roots:['/demo']}
  assert.equal(capabilities(session,false).send,false)
  assert.equal(capabilities({...session,nativeID:'invalid'},true).send,false)
  assert.equal(capabilities({...session,roots:[]},true).send,false)
  for (const agent of ['cursor','antigravity','codex']) {
    const {send} = capabilities({...session,agent},true)
    const app = createSSRApp({render: () => h(Composer, {name:agent,sendable:send,modelValue:'draft',
      live:false,blocked:false,busyElsewhere:false,'aria-haspopup':undefined})})
    app.component('Icon',Icon)
    const html = await renderToString(app)
    assert.doesNotMatch(html,/aria-label="复制上下文"|aria-label="交给其他应用"/)
    assert.doesNotMatch(html, />(发送|复制上下文|交给其他应用)</)
    assert.equal(html.includes('<textarea'),agent==='codex')
    assert.equal(html.includes('aria-label="发送"'),agent==='codex')
  }
})

test('composer uses named icons for submit, retry and stop, and keeps approval choices explicit', async () => {
  const { default: Composer } = await vite.ssrLoadModule('/src/ChatComposer.vue')
  const { default: Icon } = await vite.ssrLoadModule('/src/Icon.vue')
  for (const [label,type] of [['发送','submit'],['重试','submit'],['停止','button']]) {
    const live = label === '停止'
    const app = createSSRApp({render: () => h(Composer, {
      name:'Codex',sendable:true,modelValue:'draft',handoff:true,readable:true,
      live,blocked:live,busyElsewhere:label==='重试',approval:live ? ['key','pwd'] : undefined
    })})
    app.component('Icon', Icon)
    const html = await renderToString(app)
    assert.match(html,new RegExp('<button[^>]*type="'+type+'"[^>]*aria-label="'+label+'(?:（[^>]*）)?"[^>]*title="'+label+'[^>]*><svg'))
    assert.doesNotMatch(html,/>(发送|重试|停止)</)
    if (live) {
      assert.match(html,/>拒绝</)
      assert.match(html,/>允许一次</)
    }
  }
})

test('busy retries preserve drafts, final messages replace deltas and stale streams are ignored', async t => {
  globalThis.matchMedia = () => ({matches:false})
  globalThis.document = {documentElement:{dataset:{},style:{setProperty(){}}}}
  let finish
  globalThis.window = {setTimeout:()=>0,__TAURI__:{core:{invoke:async (_, {input}) =>
    input.op === 'sendTurn' ? new Promise(resolve => {finish = resolve}) : {activity:{},statuses:[]}}}}
  t.after(() => {
    delete globalThis.matchMedia
    delete globalThis.document
    delete globalThis.window
  })
  const state = await vite.ssrLoadModule('/src/workbench.ts')
  const {sendTurn, receive, turns, occupied, canSend} = await vite.ssrLoadModule('/src/turns.ts')
  const session = {id:'test',nativeID:'00000000-0000-4000-8000-000000000002',agent:'codex',roots:['/demo']}
  const id = session.id
  canSend.value = true
  state.drafts.set(id,'first')
  const initial = sendTurn(session,'demo','first')
  finish({status:'busy'})
  await initial
  assert.equal(occupied.has(id),true)
  assert.equal(state.drafts.get(id),'first')
  const retry = sendTurn(session,'demo','first')
  receive(id,{type:'started',turn:'new'})
  assert.equal(state.drafts.has(id),false)
  state.drafts.set(id,'first')
  receive(id,{type:'delta',turn:'new',item:'a',text:'a'})
  receive(id,{type:'delta',turn:'old',item:'a',text:'ignored'})
  receive(id,{type:'delta',turn:'new',item:'a',text:'b'})
  const live = turns.get(id)
  assert.equal(live.replies.get('a').text,'ab')
  receive(id,{type:'message',turn:'new',item:'a',phase:'final_answer',text:'abc'})
  receive(id,{type:'delta',turn:'new',item:'a',text:'late'})
  assert.equal(live.replies.get('a').text,'abc')
  receive(id,{type:'approval',key:'k',details:{command:'pwd'}})
  assert.equal(state.runs.get(state.runKey(session)).status,'waitingApproval')
  receive(id,{type:'resolved',key:'k'})
  assert.equal(state.runs.get(state.runKey(session)).status,'running')
  finish({status:'completed'})
  await retry
  assert.equal(turns.has(id),false)
  assert.equal(occupied.has(id),false)
  assert.equal(state.drafts.get(id),'first')
  assert.equal(state.runs.get(state.runKey(session)).status,'completed')
  state.drafts.delete(id)
  canSend.value = false
})

test('background stop queues a read behind the in-flight poll and retries delayed writes only briefly', async t => {
  const state = await vite.ssrLoadModule('/src/workbench.ts')
  const { useConversation } = await vite.ssrLoadModule('/src/useConversation.ts')
  const selected = shallowRef({id:'demo',nativeID:'native',agent:'cursor',roots:['/demo']})
  const previous = state.current.value
  state.current.value = {id:'demo'}
  const pending = []
  let tick, conversation
  const listeners = {addEventListener(){},removeEventListener(){}}
  globalThis.document = {...listeners, hidden:true}
  globalThis.window = {...listeners, setInterval(cb){tick = cb}, clearInterval(){},setTimeout:()=>0,
    __TAURI__:{core:{invoke:async (_, {input}) => input.op === 'read'
      ? {cursor:'first',messages:[]} : new Promise(resolve => pending.push(resolve))}}}
  const {createApp} = createRenderer({createComment:()=>({}),insert(){},remove(){},parentNode(){}})
  const app = createApp({setup(){conversation = useConversation(selected); return () => null}})
  t.after(() => {
    app.unmount()
    state.clearHookState('cursor')
    state.current.value = previous
    delete globalThis.window
    delete globalThis.document
  })
  const flush = () => new Promise(resolve => setImmediate(resolve))
  app.mount({})
  await flush()
  const event = {...selected.value,status:'running',turn:'test',time:Date.now()}
  state.updateRun(event,true)
  await flush()
  assert.equal(state.hookReceipts.has('cursor:beforeSubmitPrompt'),false)
  state.updateRun({...event,hook:'stop',time:event.time+1,status:'completed'})
  await flush()
  assert.equal(state.hookReceipts.get('cursor:stop'),event.time+1)
  assert.equal(pending.length,1)
  pending.shift()(null)
  await flush()
  assert.equal(pending.length,1)
  pending.shift()(null)
  await flush()
  for (let i=0;i<3;i++) {
    tick()
    pending.shift()({append:true,cursor:'last',messages:[{id:'last',role:'assistant',text:'answer'}]})
    await flush()
  }
  tick()
  assert.equal(pending.length,0)
  assert.equal(conversation.messages.value.length,1)
  assert.equal(conversation.messages.value[0].text,'answer')
  state.clearHookState('cursor')
  assert.equal(state.hookReceipts.has('cursor:stop'),false)
  assert.equal(conversation.status.value,undefined)
})
