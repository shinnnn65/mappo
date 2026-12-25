import { type Workspace } from './bridge'

export type OrganizeStatusTab = 'discovered' | 'bench' | 'included' | 'ignored'

export interface OrganizeRules {
  newToInbox: boolean
  autoSubsume: boolean
  filterNoise: boolean
  dormantDays: number
  clusterRemotes: boolean
}

export type OrganizeDecision =
  | { kind: 'claimed'; spaceId?: string }
  | { kind: 'pinned' }
  | { kind: 'subsumed'; workspaceId: string; reason?: string }
  | { kind: 'archived' }

export interface OrganizePrefs {
  onboarded: boolean
  rules: OrganizeRules
  decisions: Record<string, OrganizeDecision>
}

export interface IncludedEntry {
  item: Workspace
  workspaceId: string
  workspaceName: string
  reason: string
  auto: boolean
}

export interface MergeHint {
  targetWorkspace: Workspace
  sharedRoots: string[]
  extraRoots: string[]
  jaccard: number
}

export interface RemoteHint {
  remote: string
  kind: 'clone' | 'worktree'
  branch: string
  mainPath: string
  mainWorkspaceId?: string
  mainWorkspaceName?: string
  siblingCount: number
}

export interface DiscoveredEntry {
  item: Workspace
  latestTs: number
  days: number | null
  mergeHint?: MergeHint
  remoteHint?: RemoteHint
}

export interface IgnoredEntry {
  item: Workspace
  category: 'noise' | 'dormant' | 'manual'
  reason: string
  isSaved?: boolean
}

export interface OrganizeSummary {
  rawTotal: number
  activeSaved: Workspace[]
  benchFromDetected: Workspace[]
  benchWorkspaces: Workspace[]
  discovered: DiscoveredEntry[]
  included: IncludedEntry[]
  ignored: IgnoredEntry[]
  ignoredDetectedCount: number
  noiseCount: number
  dormantCount: number
  manualIgnoredCount: number
  mergeHintCount: number
  remoteHintCount: number
}

export const defaultOrganizeRules: OrganizeRules = {
  newToInbox: true,
  autoSubsume: true,
  filterNoise: true,
  dormantDays: 30,
  clusterRemotes: true
}

export function normalizeOrganizePrefs(raw: unknown): OrganizePrefs {
  const source = raw && typeof raw === 'object' ? (raw as Record<string, unknown>) : {}
  const rawRules = source.rules && typeof source.rules === 'object' ? (source.rules as Record<string, unknown>) : {}
  const dormant = typeof rawRules.dormantDays === 'number' && Number.isFinite(rawRules.dormantDays)
    ? rawRules.dormantDays
    : defaultOrganizeRules.dormantDays
  const rawDecisions = source.decisions && typeof source.decisions === 'object'
    ? (source.decisions as Record<string, unknown>)
    : {}
  const decisions: Record<string, OrganizeDecision> = {}
  for (const [id, entry] of Object.entries(rawDecisions)) {
    if (!entry || typeof entry !== 'object') continue
    const d = entry as Record<string, unknown>
    if (d.kind === 'claimed') {
      decisions[id] = typeof d.spaceId === 'string' && d.spaceId ? { kind: 'claimed', spaceId: d.spaceId } : { kind: 'claimed' }
    } else if (d.kind === 'pinned') {
      decisions[id] = { kind: 'pinned' }
    } else if (d.kind === 'archived') {
      decisions[id] = { kind: 'archived' }
    } else if (d.kind === 'subsumed' && typeof d.workspaceId === 'string' && d.workspaceId) {
      decisions[id] = {
        kind: 'subsumed',
        workspaceId: d.workspaceId,
        ...(typeof d.reason === 'string' && d.reason ? { reason: d.reason } : {})
      }
    }
  }
  return {
    onboarded: !!source.onboarded,
    rules: {
      newToInbox: typeof rawRules.newToInbox === 'boolean' ? rawRules.newToInbox : defaultOrganizeRules.newToInbox,
      autoSubsume: typeof rawRules.autoSubsume === 'boolean' ? rawRules.autoSubsume : defaultOrganizeRules.autoSubsume,
      filterNoise: typeof rawRules.filterNoise === 'boolean' ? rawRules.filterNoise : defaultOrganizeRules.filterNoise,
      dormantDays: dormant,
      clusterRemotes: typeof rawRules.clusterRemotes === 'boolean' ? rawRules.clusterRemotes : defaultOrganizeRules.clusterRemotes
    },
    decisions
  }
}

export function noiseLabel(reason: string): string {
  switch (reason) {
    case 'system_dir': return '系统目录'
    case 'temp_cache': return '临时目录'
    case 'deleted_worktree': return '失效工作树'
    case 'deleted_sandbox': return '失效沙箱'
    case 'deleted_download': return '失效下载目录'
    case 'missing_project': return '路径已失效'
    default: return '噪声目录'
  }
}

function parseTime(iso?: string): number {
  if (!iso) return 0
  const ts = Date.parse(iso)
  return Number.isFinite(ts) ? ts : 0
}

export function daysSince(iso: string | undefined, now = Date.now()): number | null {
  const ts = parseTime(iso)
  if (!ts) return null
  const diff = Math.max(0, now - ts)
  return Math.floor(diff / 86_400_000)
}

export function ageLabel(iso: string | undefined, now = Date.now()): string {
  const days = daysSince(iso, now)
  if (days === null) return '无记录'
  if (days === 0) return '今天'
  if (days === 1) return '昨天'
  return `${days} 天前`
}

export function itemTimestamp(item: Workspace, activityMap: Record<string, string>): number {
  return Math.max(parseTime(activityMap[item.id]), parseTime(item.activity))
}

export function itemAgents(item: Workspace): string[] {
  if (item.agents?.length) return item.agents
  const guessed: string[] = []
  const lower = (item.sources || []).join(' ').toLowerCase()
  for (const agent of ['cursor', 'codex', 'antigravity', 'dsh']) {
    if (lower.includes(agent)) guessed.push(agent)
  }
  return guessed
}

function rootMetaFor(item: Workspace, root: string) {
  return item.meta?.roots.find(r => r.path === root)
}

function findDirectMergeHint(
  item: Workspace,
  benchSets: { ws: Workspace; set: Set<string>; isSaved: boolean }[]
): MergeHint | undefined {
  if (!item.roots.length || !benchSets.length) return undefined
  let best: { hint: MergeHint; isSaved: boolean } | undefined
  for (const candidate of benchSets) {
    const sharedRoots: string[] = []
    const extraRoots: string[] = []
    for (const root of item.roots) {
      if (candidate.set.has(root)) sharedRoots.push(root)
      else extraRoots.push(root)
    }
    if (!sharedRoots.length || !extraRoots.length || extraRoots.length > 4) continue
    const unionSize = candidate.set.size + extraRoots.length
    const jaccard = unionSize ? sharedRoots.length / unionSize : 0
    const minLen = Math.min(item.roots.length, candidate.ws.roots.length)
    const overlapRatio = minLen ? sharedRoots.length / minLen : 0
    // Strict 1-hop direct high-overlap gate (no transitive chaining)
    if (jaccard < 0.4 && sharedRoots.length < 2 && overlapRatio < 0.5) continue
    const hint: MergeHint = {
      targetWorkspace: candidate.ws,
      sharedRoots,
      extraRoots,
      jaccard
    }
    if (!best) {
      best = { hint, isSaved: candidate.isSaved }
      continue
    }
    if (candidate.isSaved !== best.isSaved) {
      if (candidate.isSaved) best = { hint, isSaved: true }
      continue
    }
    if (hint.sharedRoots.length > best.hint.sharedRoots.length ||
      (hint.sharedRoots.length === best.hint.sharedRoots.length && hint.jaccard > best.hint.jaccard)) {
      best = { hint, isSaved: candidate.isSaved }
    }
  }
  return best?.hint
}

export function onboardingCandidates(summary: OrganizeSummary, limit = 10) {
  const ranked = [...summary.discovered].sort((a, b) => {
    const aMulti = a.item.roots.length > 1 ? 1 : 0
    const bMulti = b.item.roots.length > 1 ? 1 : 0
    if (a.latestTs && b.latestTs) {
      const dayA = Math.floor(a.latestTs / 86_400_000)
      const dayB = Math.floor(b.latestTs / 86_400_000)
      if (dayA !== dayB) return dayB - dayA
      if (aMulti !== bMulti) return bMulti - aMulti
      return b.latestTs - a.latestTs
    }
    if (a.latestTs !== b.latestTs) return b.latestTs - a.latestTs
    return bMulti - aMulti
  })
  const candidates = ranked.slice(0, limit)
  const preselectCount = Math.min(5, Math.max(0, Math.min(3, candidates.length)))
  const preselectedIds = candidates.slice(0, preselectCount).map(entry => entry.item.id)
  return { candidates, preselectedIds }
}

export function classifyWorkspaces(params: {
  saved: Workspace[]
  detected: Workspace[]
  spaces: { id: string; members: string[] }[]
  defaultSpaceId: string
  activityMap: Record<string, string>
  organize: OrganizePrefs
  now?: number
}): OrganizeSummary {
  const { saved, detected, spaces, defaultSpaceId, activityMap, organize } = params
  const now = params.now ?? Date.now()
  const { rules, decisions } = organize

  const customSpaceOwners = new Set<string>()
  for (const space of spaces) {
    if (space.id === defaultSpaceId) continue
    for (const id of space.members) customSpaceOwners.add(id)
  }

  const allById = new Map<string, Workspace>()
  for (const w of saved) allById.set(w.id, w)
  for (const w of detected) allById.set(w.id, w)

  const activeSaved: Workspace[] = []
  const ignored: IgnoredEntry[] = []
  for (const w of saved) {
    if (decisions[w.id]?.kind === 'archived') {
      ignored.push({ item: w, category: 'manual', reason: '手动忽略', isSaved: true })
    } else {
      activeSaved.push(w)
    }
  }

  const savedIds = new Set(activeSaved.map(w => w.id))
  const benchFromDetected: Workspace[] = []
  const included: IncludedEntry[] = []
  const undecided: Workspace[] = []
  let ignoredDetectedCount = 0

  // Step A: explicit user decisions (plus custom space membership)
  for (const item of detected) {
    const dec = decisions[item.id]
    if (dec) {
      if (dec.kind === 'claimed' || dec.kind === 'pinned') {
        benchFromDetected.push(item)
      } else if (dec.kind === 'archived') {
        ignored.push({ item, category: 'manual', reason: '手动忽略' })
        ignoredDetectedCount++
      } else if (dec.kind === 'subsumed') {
        const target = allById.get(dec.workspaceId)
        included.push({
          item,
          workspaceId: dec.workspaceId,
          workspaceName: target ? target.name : '原工作区',
          reason: dec.reason || '手动纳入',
          auto: false
        })
      }
      continue
    }
    if (customSpaceOwners.has(item.id)) {
      benchFromDetected.push(item)
      continue
    }
    undecided.push(item)
  }

  const activeBench: Workspace[] = [...activeSaved, ...benchFromDetected]
  const benchSets = activeBench
    .map(ws => ({ ws, set: new Set(ws.roots), isSaved: savedIds.has(ws.id) }))
    .sort((a, b) => {
      if (a.isSaved !== b.isSaved) return a.isSaved ? -1 : 1
      return b.ws.roots.length - a.ws.roots.length
    })

  // Step B: noise, auto-include (100% subset, order-insensitive), and dormant filter
  const remaining: Workspace[] = []
  for (const item of undecided) {
    if (rules.filterNoise && (item.meta?.noise || item.meta?.missing)) {
      ignored.push({
        item,
        category: 'noise',
        reason: noiseLabel(item.meta?.noise || (item.meta?.missing ? 'missing_project' : ''))
      })
      ignoredDetectedCount++
      continue
    }
    if (rules.autoSubsume && item.roots.length > 0) {
      const covering = benchSets.find(entry => item.roots.every(r => entry.set.has(r)))
      if (covering) {
        included.push({
          item,
          workspaceId: covering.ws.id,
          workspaceName: covering.ws.name,
          reason: `目录已包含于 ${covering.ws.name}`,
          auto: true
        })
        continue
      }
    }
    const iso = activityMap[item.id] || item.activity
    const days = daysSince(iso, now)
    if (rules.dormantDays > 0 && days !== null && days > rules.dormantDays) {
      ignored.push({
        item,
        category: 'dormant',
        reason: `超过 ${rules.dormantDays} 天未活动`
      })
      ignoredDetectedCount++
      continue
    }
    remaining.push(item)
  }

  // Step C: index Git remotes across workbench + remaining discovered items
  const pathsByRemote = new Map<string, Set<string>>()
  const mainByRemote = new Map<string, { path: string; ws?: Workspace; ts: number }>()
  if (rules.clusterRemotes) {
    for (const ws of activeBench) {
      const ts = itemTimestamp(ws, activityMap)
      for (const root of ws.roots) {
        const meta = rootMetaFor(ws, root)
        if (!meta?.remote) continue
        let set = pathsByRemote.get(meta.remote)
        if (!set) { set = new Set(); pathsByRemote.set(meta.remote, set) }
        set.add(root)
        const existing = mainByRemote.get(meta.remote)
        if (!existing || ts > existing.ts) {
          mainByRemote.set(meta.remote, { path: root, ws, ts })
        }
      }
    }
    for (const item of remaining) {
      const meta = rootMetaFor(item, item.roots[0]) || item.meta?.roots.find(r => r.remote)
      if (!meta?.remote) continue
      let set = pathsByRemote.get(meta.remote)
      if (!set) { set = new Set(); pathsByRemote.set(meta.remote, set) }
      set.add(meta.path)
      if (!mainByRemote.has(meta.remote) && meta.gitKind !== 'worktree') {
        mainByRemote.set(meta.remote, { path: meta.path, ts: itemTimestamp(item, activityMap) })
      }
    }
  }

  // Step D: build DiscoveredEntry list with 1-hop direct merge hints and remote hints
  const discovered: DiscoveredEntry[] = remaining.map(item => {
    const iso = activityMap[item.id] || item.activity
    const latestTs = itemTimestamp(item, activityMap)
    const days = daysSince(iso, now)
    const mergeHint = findDirectMergeHint(item, benchSets)
    let remoteHint: RemoteHint | undefined
    if (rules.clusterRemotes && item.roots.length > 0) {
      const meta = rootMetaFor(item, item.roots[0]) || item.meta?.roots.find(r => r.remote || r.gitKind === 'worktree')
      if (meta) {
        const siblingCount = meta.remote ? (pathsByRemote.get(meta.remote)?.size || 0) : 0
        const isWorktree = meta.gitKind === 'worktree'
        if (isWorktree || siblingCount >= 2) {
          const main = meta.remote ? mainByRemote.get(meta.remote) : undefined
          const mainPath = isWorktree && meta.parentRepo ? meta.parentRepo : (main?.path || '')
          if (mainPath !== meta.path || isWorktree) {
            remoteHint = {
              remote: meta.remote,
              kind: isWorktree ? 'worktree' : 'clone',
              branch: meta.branch,
              mainPath,
              mainWorkspaceId: main?.ws?.id,
              mainWorkspaceName: main?.ws?.name,
              siblingCount: Math.max(siblingCount, isWorktree ? 2 : 0)
            }
          }
        }
      }
    }
    return { item, latestTs, days, mergeHint, remoteHint }
  })

  // Keep relative discovery order when timestamps tie (preserving legacy flat-mode behavior)
  discovered.sort((a, b) => {
    if (!a.latestTs && !b.latestTs) return 0
    return b.latestTs - a.latestTs
  })

  const benchWorkspaces = rules.newToInbox
    ? activeBench
    : [...activeBench, ...remaining]

  let noiseCount = 0
  let dormantCount = 0
  let manualIgnoredCount = 0
  for (const entry of ignored) {
    if (entry.category === 'noise') noiseCount++
    else if (entry.category === 'dormant') dormantCount++
    else manualIgnoredCount++
  }

  return {
    rawTotal: detected.length,
    activeSaved,
    benchFromDetected,
    benchWorkspaces,
    discovered,
    included,
    ignored,
    ignoredDetectedCount,
    noiseCount,
    dormantCount,
    manualIgnoredCount,
    mergeHintCount: discovered.filter(e => !!e.mergeHint).length,
    remoteHintCount: discovered.filter(e => !!e.remoteHint).length
  }
}
