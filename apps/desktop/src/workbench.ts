import { computed, reactive, ref, shallowRef, watch, watchEffect } from 'vue'
import { nameOf, request, type Workspace, type Tree, type Change, type RunEvent, type RunStatus, type Session } from './bridge'

export const tabs = ['变更', '会话', '概览', '文件']
export const icons = ['branch', 'chat', 'grid', 'doc']
export const agents = ['cursor', 'codex', 'antigravity', 'dsh']
export const hookAgents = ['cursor', 'codex', 'antigravity']
export function label(agent: string, editor = true) {
  if (agent === 'dsh') return 'DeepSeek Harness'
  return agent === 'antigravity' && editor ? 'Antigravity IDE' : agent[0].toUpperCase() + agent.slice(1)
}
type SortMode = 'activity' | 'manual'
export type ChangeView = 'tree' | 'flat'
export interface Space {
  id: string
  name: string
  members: string[]
  sort?: SortMode
}
export const defaultSpace = 'default'
export const defaults = {
  appearance: '系统', defaultAgent: 'cursor', defaultBrowserMode: '变更',
  restoreLastWorkspace: true, watchChanges: true, chatFontSize: 14,
  changeView: 'tree' as ChangeView,
  workspaceSort: 'activity' as SortMode,
  workspaceOrder: [] as string[]
}
export const prefs = reactive({
  ...defaults, lastWorkspace: '',
  workspaceNames: {} as Record<string, string>,
  spaces: [{ id: defaultSpace, name: '工作区', members: [] }] as Space[]
})
export const saved = shallowRef<Workspace[]>([])
export const detected = shallowRef<Workspace[]>([])
export const workspaces = computed(() => [...saved.value, ...detected.value])
export const current = shallowRef<Workspace>()
export const editing = ref<Workspace>()
export const renaming = ref<{ item: Workspace; name: string }>()
export function workspaceName(item?: Workspace) {
  return item ? prefs.workspaceNames[item.id] || item.name : ''
}
export function renameWorkspace(item: Workspace) {
  renaming.value = { item, name: workspaceName(item) }
}
function setWorkspaceName(item: Workspace, name: string) {
  if (name === item.name) delete prefs.workspaceNames[item.id]
  else prefs.workspaceNames[item.id] = name
}
export function saveWorkspaceName() {
  const draft = renaming.value
  if (!draft?.name.trim()) return
  setWorkspaceName(draft.item, draft.name.trim())
  renaming.value = undefined
}
export function matchesWorkspace(item: Workspace, query: string) {
  return !query || [workspaceName(item), item.name, ...item.sources, ...item.roots]
    .some(value => value.toLowerCase().includes(query))
}
export const settings = ref('')
export const configPath = ref('')
export const search = ref('')
export const directoryOptions = ['全部', '单目录', '多目录'] as const
export const sourceOptions = ['全部', '已保存', '自动发现'] as const
export const directoryFilter = ref<typeof directoryOptions[number]>('全部')
export const sourceFilter = ref<typeof sourceOptions[number]>('全部')
const activity = shallowRef<Record<string, string>>({})
export const currentActivity = computed(() => current.value && activity.value[current.value.id])
let loadingActivity = false
let refreshQueued = false
export async function refreshActivity() {
  if (loadingActivity) {
    refreshQueued = true
    return
  }
  loadingActivity = true
  try {
    const result = await request('activity')
    activity.value = result.activity
    for (const event of result.statuses) updateRun(event, true)
  } catch {
    // Keep the last successful snapshot until the next refresh.
  } finally {
    loadingActivity = false
    if (refreshQueued) {
      refreshQueued = false
      void refreshActivity()
    }
  }
}
const byActivity = computed(() => {
  const fallback = new Map(detected.value.map(w => [w.roots.join('\0'), w.activity]))
  const native = (w: Workspace) => w.activity || fallback.get(w.roots.join('\0')) || ''
  const times = activity.value
  return [...workspaces.value].sort((a, b) => {
    if (times[a.id] || times[b.id]) return (times[b.id] || '').localeCompare(times[a.id] || '')
    return native(b).localeCompare(native(a))
  })
})
const byHand = computed(() => {
  const rank = new Map(prefs.workspaceOrder.map((id, i) => [id, i]))
  return [...byActivity.value].sort((a, b) =>
    (rank.get(a.id) ?? rank.size) - (rank.get(b.id) ?? rank.size))
})
export function setWorkspaceSort(mode: SortMode, spaceId = defaultSpace, order?: string[]) {
  const space = prefs.spaces.find(s => s.id === spaceId)
  if (!space) return
  if (mode === 'manual') {
    // A drag replaces only the target group's order. A menu choice restores the last manual order.
    const members = new Set(order)
    prefs.workspaceOrder = [...(order || []), ...byHand.value.map(w => w.id).filter(id => !members.has(id))]
  }
  if (spaceId === defaultSpace) prefs.workspaceSort = mode
  else space.sort = mode
}
export function moveWorkspace(id: string, targetId: string, after = false, spaceId?: string) {
  const source = orderedSpaces.value.find(group => group.items.some(w => w.id === id))
  const target = spaceId ? orderedSpaces.value.find(group => group.space.id === spaceId) : source
  if (!source || !target || id === targetId) return

  const order = target.items.map(w => w.id)
  const from = order.indexOf(id)
  if (from >= 0) order.splice(from, 1)
  const index = targetId ? order.indexOf(targetId) : 0
  if (index < 0) return
  const to = index + (after ? 1 : 0)
  if (from === to) return
  order.splice(to, 0, id)
  if (source !== target) {
    source.space.members = source.space.members.filter(key => key !== id)
    if (target.space.id !== defaultSpace) target.space.members.push(id)
  }
  setWorkspaceSort('manual', target.space.id, order)
}
export function saveSpace(id: string, name: string, members: string[]) {
  const selected = new Set(members)
  const existing = prefs.spaces.find(s => s.id === id)
  if (!existing) {
    const index = prefs.spaces.findIndex(s => s.id === defaultSpace)
    prefs.spaces.splice(index, 0, { id, name, members })
  } else {
    existing.name = name
    existing.members = members
  }
  for (const space of prefs.spaces) {
    if (space.id !== id) space.members = space.members.filter(key => !selected.has(key))
  }
}
export function moveSpace(id: string, delta: number, dragged = false) {
  const from = prefs.spaces.findIndex(s => s.id === id)
  const to = from + delta
  if (!delta || from < 0 || to < 0 || to >= prefs.spaces.length) return
  const group = orderedSpaces.value[from]
  if (dragged && group.sort !== 'manual') setWorkspaceSort('manual', id, group.items.map(w => w.id))
  prefs.spaces.splice(to, 0, ...prefs.spaces.splice(from, 1))
}
export function removeSpace(id: string) {
  if (id !== defaultSpace) prefs.spaces = prefs.spaces.filter(s => s.id !== id)
}
const orderedSpaces = computed(() => {
  const owner = new Map<string, string>()
  for (const space of prefs.spaces) {
    for (const key of space.members) owner.set(key, space.id)
  }
  return prefs.spaces.map(space => {
    const sort = space.id === defaultSpace ? prefs.workspaceSort : space.sort || 'activity'
    const ordered = sort === 'manual' ? byHand.value : byActivity.value
    const items = ordered.filter(item => (owner.get(item.id) || defaultSpace) === space.id)
    return { space, sort, items }
  })
})
export const visibleSpaces = computed(() => {
  const query = search.value.trim().toLowerCase()
  const savedIds = new Set(saved.value.map(w => w.id))
  return orderedSpaces.value.map(group => ({
    ...group,
    items: group.items.filter(item => {
      if (sourceFilter.value === '已保存' && !savedIds.has(item.id)) return false
      if (sourceFilter.value === '自动发现' && savedIds.has(item.id)) return false
      if (directoryFilter.value === '单目录' && item.roots.length !== 1) return false
      if (directoryFilter.value === '多目录' && item.roots.length < 2) return false
      return matchesWorkspace(item, query)
    })
  }))
})
export const visibleWorkspaces = computed(() => visibleSpaces.value.flatMap(group => group.items))
export function clearWorkspaceFilters() {
  directoryFilter.value = '全部'
  sourceFilter.value = '全部'
}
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
export const runLabels: Record<RunStatus, string> = {
  running: '运行中', waitingApproval: '待审批', waitingInput: '待回答',
  completed: '已完成', failed: '失败', interrupted: '已中断'
}
export const hookReceipts = reactive(new Map<string, number>())
export const sessionListVersion = ref(0)
export const runs = reactive(new Map<string, RunEvent>())
export function clearHookState(agent: string) {
  for (const key of hookReceipts.keys()) if (key.startsWith(agent + ':')) hookReceipts.delete(key)
  for (const [key, event] of runs) if (event.agent === agent && event.hook) runs.delete(key)
}
export const runKey = (item: Pick<RunEvent, 'agent' | 'variant' | 'nativeID'>) =>
  [item.agent, item.variant || '', item.nativeID].join(':')
export const isActive = (status?: RunStatus) =>
  status === 'running' || status === 'waitingApproval' || status === 'waitingInput'
const sessionRoots = new Map<string, string[]>()
const retired = new Map<string, number>()
const activeTTL = 15 * 60_000
const ttl = (status: RunStatus) => isActive(status) ? activeTTL : 120_000

// Only cache directory metadata. Hooks can omit cwd, especially on completion.
export function registerSessions(sessions: Session[]) {
  for (const session of sessions) {
    if (!session.roots.length) continue
    const key = runKey(session)
    sessionRoots.set(key,session.roots)
    const run = runs.get(key)
    if (run && !run.roots.length) run.roots = session.roots
  }
}
export function updateRun(event: RunEvent, fromLog = false) {
  const now = Date.now()
  if (!Object.hasOwn(runLabels, event.status) || !agents.includes(event.agent) ||
      typeof event.nativeID !== 'string' || !event.nativeID ||
      (event.turn != null && typeof event.turn !== 'string') ||
      !Array.isArray(event.roots) || !event.roots.every(r => typeof r === 'string') ||
      !Number.isFinite(event.time) || event.time > now + 5000 || now - event.time > ttl(event.status)) return
  if (event.hook && /^[a-zA-Z]{1,48}$/.test(event.hook)) {
    const receipt = event.agent + ':' + event.hook
    if (event.time > (hookReceipts.get(receipt) || 0)) hookReceipts.set(receipt, event.time)
  }
  const key = runKey(event)
  const prior = runs.get(key)
  const changedTurn = prior?.turn && event.turn && prior.turn !== event.turn
  const active = isActive(event.status)
  const turnKey = key + ':' + event.turn
  if (event.turn && retired.has(turnKey) && (active || prior?.turn !== event.turn)) return
  if (prior) {
    if (prior.time > event.time || (changedTurn && isActive(prior.status) && !active)) return
    if (!changedTurn && fromLog && !event.hook && prior.status.startsWith('waiting') && event.status === 'running') return
    if (prior.time === event.time && !changedTurn && !isActive(prior.status) && active) return
    if (changedTurn) retired.set(key + ':' + prior.turn, now + activeTTL)
  }
  // Some lifecycle hooks omit the turn ID even when the app server supplied it.
  const turn = event.turn || (isActive(prior?.status) ? prior?.turn : undefined)
  if (!active && turn) retired.set(key + ':' + turn, now + activeTTL)
  const roots = event.roots.length ? event.roots :
    (prior?.roots.length ? prior.roots : sessionRoots.get(key) || [])
  if (fromLog && prior?.time === event.time && prior.status === event.status && !changedTurn && prior.roots.length) return
  runs.set(key, {...event, roots, turn})
  if (prior && isActive(prior.status) && !active) toast(label(event.agent, false) + ' · ' + runLabels[event.status])
}
export function expireRuns(now: number) {
  for (const [key, event] of runs) {
    if (now - event.time > ttl(event.status)) runs.delete(key)
  }
  for (const [key, until] of retired) if (until <= now) retired.delete(key)
}
const knownTrees = reactive(new Map<string, string[]>())
export const workspaceRuns = computed(() => {
  const result = new Map<string, { count: number; waiting: boolean }>()
  for (const run of runs.values()) {
    if (!isActive(run.status)) continue
    const owners = new Set<string>()
    for (const path of run.roots) {
      let best = -1
      const matches = new Set<string>()
      for (const item of workspaces.value) {
        for (const root of [...item.roots, ...(knownTrees.get(item.id) || [])]) {
          if (root.length < best || !contains(root, path)) continue
          if (root.length > best) matches.clear()
          best = root.length
          matches.add(item.id)
        }
      }
      for (const id of matches) owners.add(id)
    }
    for (const id of owners) {
      const count = result.get(id) || {count: 0, waiting: false}
      count.count++
      count.waiting ||= run.status !== 'running'
      result.set(id, count)
    }
  }
  return result
})
export const sessionRunCount = computed(() =>
  current.value ? workspaceRuns.value.get(current.value.id)?.count || 0 : 0)
export const drafts = reactive(new Map<string, string>())
const media = matchMedia('(prefers-color-scheme: dark)')
const dark = ref(media.matches)
media.onchange = () => dark.value = media.matches
export const appTheme = computed(() => prefs.appearance === '深色' ||
  (prefs.appearance === '系统' && dark.value) ? 'dark' : 'light')
watchEffect(() => {
  document.documentElement.dataset.theme = appTheme.value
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
export function toggleChangeView() {
  prefs.changeView = prefs.changeView === 'tree' ? 'flat' : 'tree'
}
export function toggleChange(key: string) {
  if (folded.has(key)) folded.delete(key)
  else folded.add(key)
}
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
export function unfold({tree, change}: Row) {
  folded.delete(tree.repo)
  folded.delete(tree.root)
  folded.delete(tree.root + ':' + change.group)
  const parts = change.path.split(/[\\/]/).filter(Boolean)
  for (let index = 1; index < parts.length; index++) {
    folded.delete(tree.root + ':' + change.group + ':' + parts.slice(0, index).join('/'))
  }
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
export async function refresh(manual = true, updateActivity = manual) {
  if (!current.value) return
  if (manual) sessionVersion.value++
  if (updateActivity) void refreshActivity()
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
    if (watchChanged) knownTrees.set(current.value.id, data.filter(t => !t.error).map(t => t.root))
    if (watchChanged && data.some(t => t.linked)) void refreshActivity()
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
  refresh(true, false)
}
export function revealWorkspace(item: Workspace) {
  if (!visibleWorkspaces.value.includes(item)) {
    search.value = ''
    clearWorkspaceFilters()
  }
  openWorkspace(item)
}
export async function discover() {
  if (discovering.value) return
  discovering.value = true
  discoveryError.value = ''
  try {
    detected.value = await request('discover')
    await refreshActivity()
    const target = current.value?.id || (prefs.restoreLastWorkspace ? prefs.lastWorkspace : '')
    openWorkspace(workspaces.value.find(w => w.id === target) || byActivity.value[0])
  } catch (error) {
    discoveryError.value = String(error)
    if (!current.value) openWorkspace(saved.value[0])
  } finally {
    discovering.value = false
  }
}
export async function init() {
  let refreshRuns = 0
  await window.__TAURI__.event.listen('session-status', ({payload}) => {
    const previous = runs.get(runKey(payload))
    updateRun(payload)
    if (previous?.status === payload.status && previous.turn === payload.turn && previous.roots.length) return
    if (!refreshRuns) refreshRuns = window.setTimeout(() => {
      refreshRuns = 0
      sessionListVersion.value++
      void refreshActivity()
    }, 800)
  })
  window.setInterval(() => expireRuns(Date.now()), 10000)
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
  if (prefs.changeView !== 'flat') prefs.changeView = 'tree'
    watch(prefs, () => localStorage.setItem('preferences', JSON.stringify(prefs)), { immediate: true })
  } catch (error) { toast(String(error)) }
  await discover()
  const updateActivity = () => {
    if (!document.hidden && !settings.value && workspaces.value.length) void refreshActivity()
  }
  document.addEventListener('visibilitychange', updateActivity)
  window.setInterval(updateActivity, 15000)
}
export function edit(item: Workspace) {
  editing.value = { ...item, name: workspaceName(item), id: saved.value.some(w => w.id === item.id) ? item.id : '', roots: [...item.roots] }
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
    revealWorkspace(existing)
  } else edit({id:'',name:nameOf(paths[0]),roots:paths,sources:[]})
}
export async function save() {
  if (!editing.value) return
  const {id, name, roots} = editing.value
  const aliased = prefs.workspaceNames[id] ? saved.value.find(w => w.id === id) : undefined
  saved.value = await request('save','',{id, name: aliased ? aliased.name : name, roots:[...roots]})
  if (aliased) setWorkspaceName(aliased, name.trim())
  editing.value = undefined
  settings.value = search.value = ''
  locations.delete(saved.value[0].id)
  revealWorkspace(saved.value[0])
  void refreshActivity()
}
