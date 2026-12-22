import { computed, reactive, ref, shallowRef, watch, watchEffect } from 'vue'
import { nameOf, request, type Workspace, type Tree, type Change } from './bridge'

export const tabs = ['变更', '会话', '概览', '文件']
export const icons = ['branch', 'chat', 'grid', 'doc']
export const agents = ['cursor', 'codex', 'antigravity']
export function label(agent: string, editor = true) {
  return agent === 'antigravity' && editor ? 'Antigravity IDE' : agent[0].toUpperCase() + agent.slice(1)
}
export const defaults = {
  appearance: '系统', defaultAgent: 'cursor', defaultBrowserMode: '变更',
  restoreLastWorkspace: true, watchChanges: true, chatFontSize: 14
}
export const prefs = reactive({ ...defaults, lastWorkspace: '' })
export const saved = shallowRef<Workspace[]>([])
export const detected = shallowRef<Workspace[]>([])
export const workspaces = computed(() => [...saved.value, ...detected.value])
export const current = shallowRef<Workspace>()
export const editing = ref<Workspace>()
export const settings = ref('')
export const configPath = ref('')
export const search = ref('')
export const notice = ref('')
export const discovering = ref(false)
export const discoveryError = ref('')
export const trees = shallowRef<Tree[]>([])
export const busy = ref(false)
export const statusError = ref('')
export const monitoring = ref(false)
export const elapsed = ref(0)
export const revision = ref(0)
export const sessionVersion = ref(0)
export const drafts = reactive(new Map<string, string>())
const media = matchMedia('(prefers-color-scheme: dark)')
const dark = ref(media.matches)
media.onchange = () => dark.value = media.matches
watchEffect(() => {
  document.documentElement.dataset.theme = prefs.appearance === '深色' ||
    (prefs.appearance === '系统' && dark.value) ? 'dark' : 'light'
  document.documentElement.style.setProperty('--chat-size', prefs.chatFontSize + 'px')
})

let timer = 0
export function toast(text: string) {
  notice.value = text
  clearTimeout(timer)
  timer = window.setTimeout(() => notice.value = '', 2700)
}
export async function copy(name: string) {
  await request('copy', '', { name })
  toast('已复制')
}
export function launch(agent: string, root = '', path = '', id = '') {
  return request('launch', current.value?.id, { agent, root, path, id })
}
export function reveal(root = '', path = '', id = '') {
  return request('reveal', current.value?.id, { root, path, id })
}
export const fullPath = (root: string, path: string) => path ? root.replace(/[\\/]$/, '') + (root.includes('\\') ? '\\' : '/') + path : root
export const contains = (root: string, path: string) => path === root || path.startsWith(fullPath(root, 'x').slice(0, -1))
export function treeAt(path: string) {
  return trees.value.filter(t => contains(t.root, path)).sort((a, b) => b.root.length - a.root.length)[0]
}
export const roots = computed(() => [...new Set([...(current.value?.roots || []), ...trees.value.filter(t => !t.error).map(t => t.root)])])
export function rootLabel(path: string, all: string[] = roots.value) {
  const name = nameOf(path)
  if (all.filter(r => nameOf(r) === name).length < 2) return name
  const parts = path.split(/[\\/]/).filter(Boolean)
  return parts.length > 1 ? `${name} (${parts[parts.length - 2]})` : name
}
export const repos = computed(() => {
  const groups = new Map<string, Tree[]>()
  for (const tree of trees.value) {
    if (!tree.repo) continue
    if (!groups.has(tree.repo)) groups.set(tree.repo, [])
    groups.get(tree.repo)!.push(tree)
  }
  return [...groups].map(([id, members]) => ({
    id, members, count: members.reduce((n, t) => n + t.changes.length, 0),
    incomplete: members.some(t => t.partial || t.error)
  }))
})
export interface Row { tree: Tree; change: Change }
export const rows = computed<Row[]>(() => trees.value.flatMap(tree => tree.changes.map(change => ({ tree, change }))))
export const incomplete = computed(() => trees.value.some(t => t.error || t.partial))
export const folded = reactive(new Set<string>())
export const positions = new Map<string, number>()
export const where = reactive({ tab: '变更', root: '', path: '', group: '', filter: '', session: '' })
const locations = new Map<string, typeof where>()
export const previous = reactive<typeof where[]>([])
export const next = reactive<typeof where[]>([])
export const selected = computed(() => rows.value.findIndex(r =>
  r.tree.root === where.root && r.change.path === where.path && r.change.group === where.group))
export function go(change: Partial<typeof where>) {
  if (Object.entries(change).every(([k, v]) => where[k as keyof typeof where] === v)) return
  previous.push({ ...where })
  if (previous.length > 100) previous.shift()
  next.length = 0
  Object.assign(where, change)
}
export function move(forward: boolean) {
  const dest = (forward ? next : previous).pop()
  if (!dest) return
  const stack = forward ? previous : next
  stack.push({ ...where })
  Object.assign(where, dest)
  reconcile()
}
function changeLocation({ tree, change }: Row) {
  return { tab: '变更', root: tree.root, path: change.path, group: change.group }
}
export function select(row: Row) {
  go(changeLocation(row))
  unfold(row)
}
function unfold({tree, change}: Row) {
  folded.delete(tree.repo)
  folded.delete(tree.root)
  folded.delete(tree.root + ':' + change.group)
}
export function step(delta: number) {
  const row = rows.value[selected.value + delta]
  if (row) select(row)
}
export function browse(root: string, path = '') {
  go({ tab: '文件', root, path, group: '' })
}
export function inspect(tree: Tree) {
  if (tree.changes.length && where.tab !== '文件') select({tree, change: tree.changes[0]})
  else browse(tree.root)
}
export function tab(name: string) {
  if (where.tab === name) return
  if (name === '变更') {
    const row = rows.value[selected.value] || rows.value.find(r =>
      fullPath(r.tree.root, r.change.path) === fullPath(where.root, where.path)) || rows.value[0]
    if (row) return select(row)
    go({ tab: name, path: '', group: '' })
  } else if (name === '文件') go({ tab: name })
  else go({ tab: name, filter: '' })
}
function reconcile() {
  if (!roots.value.includes(where.root)) Object.assign(where, { root: roots.value[0], path: '', group: '' })
  if (!roots.value.includes(where.filter)) where.filter = ''
  if (where.tab === '变更' && selected.value < 0) {
    const row = rows.value[0]
    Object.assign(where, row ? changeLocation(row) : { path: '', group: '' })
  }
}

let epoch = 0
let pending = false
let debounce = 0
let burstStart = 0
const changed = new Set<string>()
let rescan = false
let watchQueue = Promise.resolve()
function monitor() {
  const id = current.value?.id
  const enabled = !!id && prefs.watchChanges
  const version = epoch
  watchQueue = watchQueue.then(async () => {
    if (version !== epoch) return
    const result = await request('watch', id, {enabled})
    if (version === epoch) monitoring.value = result
  }).catch(error => {
    monitoring.value = false
    toast(String(error))
  })
}
watch(() => prefs.watchChanges, monitor)
export async function refresh(manual = true) {
  if (!current.value) return
  if (manual) sessionVersion.value++
  if (busy.value) { pending = true; return }
  const version = epoch
  const start = performance.now()
  busy.value = true
  statusError.value = ''
  try {
    const events = manual || rescan ? [] : [...changed]
    changed.clear()
    rescan = false
    const data = await request('status', current.value.id, { roots: events })
    if (version !== epoch) return
    const watchChanged = !trees.value.length || data.map(t => t.root + t.repo + t.error).join('\0') !==
      trees.value.map(t => t.root + t.repo + t.error).join('\0')
    const initial = !trees.value.length
    trees.value = data
    elapsed.value = Math.round(performance.now() - start)
    if (initial) {
      for (const repo of repos.value) {
        if (!repo.count && !repo.incomplete) folded.add(repo.id)
        for (const tree of repo.members) if (tree.linked) folded.add(tree.root)
      }
    }
    reconcile()
    if (initial && selected.value >= 0) {
      const row = rows.value[selected.value]
      if (!row.tree.linked) unfold(row)
      else folded.delete(row.tree.repo)
    }
    const repo = treeAt(where.root)?.repo
    if (!events.length || watchChanged || events.some(path =>
      contains(where.root,path) || (repo && contains(repo,path)))) revision.value++
    if (watchChanged || manual) monitor()
  } catch (error) {
    if (version === epoch) statusError.value = String(error)
  } finally {
    if (version === epoch) {
      busy.value = false
      if (pending) { pending = false; refresh(false) }
    }
  }
}
export function openWorkspace(item?: Workspace) {
  if (current.value) locations.set(current.value.id, { ...where })
  epoch++
  clearTimeout(debounce)
  changed.clear()
  burstStart = 0
  rescan = false
  busy.value = pending = monitoring.value = false
  current.value = item
  previous.length = next.length = 0
  folded.clear()
  trees.value = []
  statusError.value = ''
  elapsed.value = 0
  monitor()
  if (!item) return
  prefs.lastWorkspace = item.id
  Object.assign(where, locations.get(item.id) ?? {
    tab: prefs.defaultBrowserMode, root: item.roots[0], path: '', group: '', session: '', filter: ''
  })
  refresh()
}
export async function discover() {
  if (discovering.value) return
  discovering.value = true
  discoveryError.value = ''
  try {
    detected.value = await request('discover')
    const target = current.value?.id || (prefs.restoreLastWorkspace ? prefs.lastWorkspace : '')
    openWorkspace(workspaces.value.find(w => w.id === target) || workspaces.value[0])
  } catch (error) {
    discoveryError.value = String(error)
    if (!current.value) openWorkspace(saved.value[0])
  } finally {
    discovering.value = false
  }
}
export async function init() {
  await window.__TAURI__.event.listen('workspace-change', ({payload: [id, paths]}) => {
    if (!prefs.watchChanges || id !== current.value?.id) return
    if (!paths.length || changed.size+paths.length>250) rescan=true
    if (!rescan) for (const path of paths) changed.add(path)
    const now = performance.now()
    if (!burstStart) burstStart = now
    clearTimeout(debounce)
    debounce = window.setTimeout(() => {
      burstStart = 0
      if (prefs.watchChanges) refresh(false)
    }, Math.max(0,Math.min(200,burstStart+1000-now)))
  })
  try {
    const data = await request('library')
    saved.value = data.items
    configPath.value = data.location
    const stored = localStorage.getItem('preferences')
    const appearance = localStorage.getItem('appearance')
    const prior = appearance === 'dark' ? '深色' : appearance === 'light' ? '浅色' : '系统'
    Object.assign(prefs, data.prefs || (stored ? JSON.parse(stored) : {appearance: prior}))
    watch(prefs, () => localStorage.setItem('preferences', JSON.stringify(prefs)), { immediate: true })
  } catch (error) { toast(String(error)) }
  await discover()
}
export function edit(item: Workspace) {
  editing.value = { ...item, id: saved.value.some(w => w.id === item.id) ? item.id : '', roots: [...item.roots] }
}
export async function choose() {
  const paths = await request('choose')
  if (!paths?.length) return
  if (editing.value) {
    editing.value.roots = [...new Set([...editing.value.roots, ...paths])]
    return
  }
  const existing = workspaces.value.find(w => JSON.stringify(w.roots) === JSON.stringify(paths))
  if (existing) {
    settings.value = ''
    openWorkspace(existing)
  } else edit({id:'',name:nameOf(paths[0]),roots:paths,sources:[]})
}
export async function save() {
  if (!editing.value) return
  const {id, name, roots} = editing.value
  saved.value = await request('save','',{id, name, roots:[...roots]})
  editing.value = undefined
  settings.value = search.value = ''
  locations.delete(saved.value[0].id)
  openWorkspace(saved.value[0])
}
