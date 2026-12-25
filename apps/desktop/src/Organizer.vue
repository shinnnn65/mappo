<script setup lang="ts">
import { computed, reactive, ref } from 'vue'
import { nameOf } from './bridge'
import AgentIcon from './AgentIcon.vue'
import { ageLabel, itemAgents, type DiscoveredEntry, type OrganizeStatusTab } from './organizer'
import {
  activeDotComparison, addToWorkbench, batchAddToWorkbench, batchIgnoreItems,
  closeOrganizer, defaultSpace, discover, discovering, ignoreWorkspaceItem,
  includeWorkspaceItem, matchesWorkspace, mergeIntoExistingWorkspace, organized,
  organizerTab, prefs, promoteIncludedToWorkbench, removeFromWorkbench,
  restoreAllIgnored, restoreWorkspaceItem, revealWorkspace, saved, settings,
  toast, workspaceName
} from './workbench'

const query = ref('')
const discoveredFilter = ref<'all' | 'merge' | 'remote'>('all')
const ignoredFilter = ref<'all' | 'noise' | 'dormant' | 'manual'>('all')
const expanded = reactive(new Set<string>())
const selected = reactive(new Set<string>())
const batchSpace = ref(defaultSpace)
// Extra directories default to UNCHECKED so nothing unrelated is swallowed silently
const checkedExtras = reactive<Record<string, boolean>>({})
const merging = ref(false)

const statusTabs = computed<{ id: OrganizeStatusTab; label: string; count: number }[]>(() => [
  { id: 'discovered', label: '发现', count: organized.value.discovered.length },
  { id: 'bench', label: '工作台', count: organized.value.benchWorkspaces.length },
  { id: 'included', label: '已纳入', count: organized.value.included.length },
  { id: 'ignored', label: '已忽略', count: organized.value.ignored.length }
])

const savedIds = computed(() => new Set(saved.value.map(w => w.id)))

const filteredDiscovered = computed(() => {
  const term = query.value.trim().toLowerCase()
  return organized.value.discovered.filter(entry => {
    if (discoveredFilter.value === 'merge' && !entry.mergeHint) return false
    if (discoveredFilter.value === 'remote' && !entry.remoteHint) return false
    return matchesWorkspace(entry.item, term)
  })
})

const filteredBench = computed(() => {
  const term = query.value.trim().toLowerCase()
  return organized.value.benchWorkspaces.filter(item => matchesWorkspace(item, term))
})

const filteredIncluded = computed(() => {
  const term = query.value.trim().toLowerCase()
  return organized.value.included.filter(entry =>
    matchesWorkspace(entry.item, term) || entry.workspaceName.toLowerCase().includes(term)
  )
})

const filteredIgnored = computed(() => {
  const term = query.value.trim().toLowerCase()
  return organized.value.ignored.filter(entry => {
    if (ignoredFilter.value !== 'all' && entry.category !== ignoredFilter.value) return false
    return matchesWorkspace(entry.item, term)
  })
})

const includedCountByWs = computed(() => {
  const map = new Map<string, number>()
  for (const entry of organized.value.included) {
    map.set(entry.workspaceId, (map.get(entry.workspaceId) || 0) + 1)
  }
  return map
})

const selectedIds = computed(() =>
  filteredDiscovered.value.filter(entry => selected.has(entry.item.id)).map(entry => entry.item.id)
)

const allSelected = computed(() =>
  filteredDiscovered.value.length > 0 && selectedIds.value.length === filteredDiscovered.value.length
)

function toggleExpand(id: string) {
  if (expanded.has(id)) expanded.delete(id)
  else expanded.add(id)
}

function toggleSelect(id: string) {
  if (selected.has(id)) selected.delete(id)
  else selected.add(id)
}

function toggleSelectAll() {
  if (allSelected.value) {
    for (const entry of filteredDiscovered.value) selected.delete(entry.item.id)
  } else {
    for (const entry of filteredDiscovered.value) selected.add(entry.item.id)
  }
}

function extraKey(itemId: string, root: string) {
  return itemId + '\0' + root
}

function toggleExtra(itemId: string, root: string, checked: boolean) {
  checkedExtras[extraKey(itemId, root)] = checked
}

function isExtraChecked(itemId: string, root: string) {
  return !!checkedExtras[extraKey(itemId, root)]
}

function spaceNameFor(id: string) {
  const found = prefs.spaces.find(s => s.members.includes(id))
  return found ? found.name : (prefs.spaces.find(s => s.id === defaultSpace)?.name || '工作区')
}

async function confirmMergeEntry(entry: DiscoveredEntry) {
  if (!entry.mergeHint || merging.value) return
  const target = entry.mergeHint.targetWorkspace
  const extras = entry.mergeHint.extraRoots.filter(root => isExtraChecked(entry.item.id, root))
  merging.value = true
  try {
    await mergeIntoExistingWorkspace([entry.item.id], target, extras)
    expanded.delete(entry.item.id)
    selected.delete(entry.item.id)
  } catch (error) {
    toast(String(error))
  } finally {
    merging.value = false
  }
}

function includeWorktreeEntry(entry: DiscoveredEntry) {
  const hint = entry.remoteHint
  if (!hint) return
  includeWorkspaceItem(
    entry.item.id,
    hint.mainWorkspaceId || hint.mainPath || entry.item.id,
    '关联工作树已纳入主工作区'
  )
}

function runBatchAdd() {
  const ids = [...selectedIds.value]
  batchAddToWorkbench(ids, batchSpace.value)
  for (const id of ids) selected.delete(id)
}

function runBatchIgnore() {
  const ids = [...selectedIds.value]
  batchIgnoreItems(ids)
  for (const id of ids) selected.delete(id)
}

function runRestoreAllIgnored() {
  restoreAllIgnored(filteredIgnored.value.map(entry => entry.item.id))
}

function openWorkspaceRow(id: string) {
  const item = organized.value.benchWorkspaces.find(w => w.id === id)
  if (!item) return
  closeOrganizer()
  revealWorkspace(item)
}

function switchTab(tab: OrganizeStatusTab) {
  organizerTab.value = tab
  selected.clear()
}
</script>

<template>
  <section class="main-card mgr-shell">
    <header class="mgr-head" data-tauri-drag-region>
      <div class="mgr-head-left">
        <button class="action-btn" @click="closeOrganizer"><Icon name="arrowLeft"/>返回工作台</button>
        <h2>管理工作区</h2>
        <span v-if="activeDotComparison.raw > activeDotComparison.shown" class="badge-compare tabular">
          <Icon name="sparkles"/>活跃角标 {{ activeDotComparison.raw }} → {{ activeDotComparison.shown }}
        </span>
      </div>
      <div class="mgr-head-right">
        <button class="action-btn" :disabled="discovering" @click="discover(false)">
          <Icon name="refresh"/>重新扫描
        </button>
        <button class="action-btn" @click="settings = '工作区'">
          <Icon name="sliders"/>整理规则
        </button>
      </div>
    </header>

    <div class="mgr-body view-fade">
      <div class="mgr-col">
        <!-- Single clickable 4-status switcher -->
        <nav class="mgr-tabs" aria-label="工作区状态">
          <button v-for="item in statusTabs" :key="item.id" type="button" class="mgr-tab"
            :class="{'is-active': organizerTab === item.id}" @click="switchTab(item.id)">
            <span>{{ item.label }}</span>
            <span class="mgr-tab-count tabular">{{ item.count }}</span>
          </button>
        </nav>

        <!-- Search & contextual filter toolbar -->
        <div class="mgr-toolbar">
          <div class="search-box mgr-search">
            <Icon name="search"/>
            <input v-model="query" type="search" placeholder="搜索名称或路径" aria-label="搜索工作区">
            <button v-if="query" aria-label="清空搜索" @click="query = ''"><Icon name="xmark"/></button>
          </div>

          <template v-if="organizerTab === 'discovered'">
            <div class="mgr-chips">
              <button class="mgr-chip" :class="{'is-active': discoveredFilter === 'all'}" @click="discoveredFilter = 'all'">全部</button>
              <button v-if="organized.mergeHintCount" class="mgr-chip" :class="{'is-active': discoveredFilter === 'merge'}" @click="discoveredFilter = 'merge'">
                建议合并 <span class="tabular">{{ organized.mergeHintCount }}</span>
              </button>
              <button v-if="organized.remoteHintCount" class="mgr-chip" :class="{'is-active': discoveredFilter === 'remote'}" @click="discoveredFilter = 'remote'">
                同仓副本 <span class="tabular">{{ organized.remoteHintCount }}</span>
              </button>
            </div>
            <label v-if="filteredDiscovered.length" class="mgr-select-all">
              <input type="checkbox" :checked="allSelected" @change="toggleSelectAll">
              <span>全选</span>
            </label>
          </template>

          <template v-else-if="organizerTab === 'ignored'">
            <div class="mgr-chips">
              <button class="mgr-chip" :class="{'is-active': ignoredFilter === 'all'}" @click="ignoredFilter = 'all'">全部</button>
              <button v-if="organized.noiseCount" class="mgr-chip" :class="{'is-active': ignoredFilter === 'noise'}" @click="ignoredFilter = 'noise'">
                噪声与失效 <span class="tabular">{{ organized.noiseCount }}</span>
              </button>
              <button v-if="organized.dormantCount" class="mgr-chip" :class="{'is-active': ignoredFilter === 'dormant'}" @click="ignoredFilter = 'dormant'">
                长期未用 <span class="tabular">{{ organized.dormantCount }}</span>
              </button>
              <button v-if="organized.manualIgnoredCount" class="mgr-chip" :class="{'is-active': ignoredFilter === 'manual'}" @click="ignoredFilter = 'manual'">
                手动忽略 <span class="tabular">{{ organized.manualIgnoredCount }}</span>
              </button>
            </div>
            <button v-if="filteredIgnored.length" class="action-btn" @click="runRestoreAllIgnored">
              全部恢复
            </button>
          </template>
        </div>

        <!-- Batch action bar for Discovered -->
        <div v-if="organizerTab === 'discovered' && selectedIds.length" class="batch-bar">
          <strong class="tabular">已选 {{ selectedIds.length }} 项</strong>
          <div class="cluster-inline-form">
            <select v-model="batchSpace" aria-label="目标空间">
              <option v-for="sp in prefs.spaces" :key="sp.id" :value="sp.id">{{ sp.name }}</option>
            </select>
            <button class="send-btn" @click="runBatchAdd">加入工作台</button>
            <button class="action-btn danger" @click="runBatchIgnore">批量忽略</button>
          </div>
        </div>

        <!-- Status 1: Discovered -->
        <template v-if="organizerTab === 'discovered'">
          <div v-if="filteredDiscovered.length" class="mgr-list">
            <div v-for="entry in filteredDiscovered" :key="entry.item.id" class="mgr-item">
              <div class="mgr-row">
                <input type="checkbox" class="mgr-check" :checked="selected.has(entry.item.id)"
                  :aria-label="'选择 ' + workspaceName(entry.item)" @change="toggleSelect(entry.item.id)">
                <button class="mgr-expand" :aria-expanded="expanded.has(entry.item.id)"
                  :aria-label="expanded.has(entry.item.id) ? '收起详情' : '展开详情'"
                  @click="toggleExpand(entry.item.id)">
                  <Icon :name="expanded.has(entry.item.id) ? 'chevDown' : 'fwd'"/>
                </button>
                <button class="mgr-main-btn" @click="toggleExpand(entry.item.id)">
                  <Icon :name="entry.item.roots.length > 1 ? 'folderOpen' : 'folder'" class="mgr-folder"/>
                  <span class="mgr-name truncate">{{ workspaceName(entry.item) }}</span>
                  <span class="org-pill tabular">{{ entry.item.roots.length }} 目录</span>
                  <span v-if="entry.mergeHint" class="org-pill is-accent truncate">
                    可并入 {{ workspaceName(entry.mergeHint.targetWorkspace) }}
                  </span>
                  <span v-else-if="entry.remoteHint?.kind === 'worktree'" class="org-pill is-purple">关联工作树</span>
                  <span v-else-if="entry.remoteHint" class="org-pill is-warn">同仓副本</span>
                </button>
                <div class="mgr-meta">
                  <span class="agent-row">
                    <AgentIcon v-for="agent in itemAgents(entry.item).slice(0, 3)" :key="agent" :agent="agent" :size="14"/>
                  </span>
                  <span class="org-muted tabular org-age">{{ ageLabel(entry.latestTs ? new Date(entry.latestTs).toISOString() : entry.item.activity) }}</span>
                </div>
                <div class="mgr-ops">
                  <template v-if="entry.mergeHint">
                    <button class="action-btn is-primary-soft" :disabled="merging" @click="toggleExpand(entry.item.id)">
                      并入…
                    </button>
                    <button class="action-btn" @click="addToWorkbench(entry.item.id, defaultSpace)">加入工作台</button>
                  </template>
                  <template v-else-if="entry.remoteHint?.kind === 'worktree' && entry.remoteHint.mainWorkspaceId">
                    <button class="action-btn is-primary-soft" @click="includeWorktreeEntry(entry)">纳入主工作区</button>
                    <button class="action-btn" @click="addToWorkbench(entry.item.id, defaultSpace)">加入工作台</button>
                  </template>
                  <button v-else class="action-btn is-primary-soft" @click="addToWorkbench(entry.item.id, defaultSpace)">加入工作台</button>
                  <button class="action-btn ghost-danger" @click="ignoreWorkspaceItem(entry.item.id)">忽略</button>
                </div>
              </div>

              <!-- Collapsed-by-default detail drawer -->
              <div v-if="expanded.has(entry.item.id)" class="mgr-detail">
                <div v-if="entry.mergeHint" class="mgr-detail-block">
                  <div class="mgr-detail-title">
                    与「{{ workspaceName(entry.mergeHint.targetWorkspace) }}」共享 {{ entry.mergeHint.sharedRoots.length }} 个目录。可选勾选新增目录，未勾选则仅纳入原记录：
                  </div>
                  <div v-for="root in entry.mergeHint.sharedRoots" :key="'s:' + root" class="mgr-dir-line">
                    <span class="org-pill is-ok">已在目标中</span>
                    <span class="mono truncate" :title="root">{{ root }}</span>
                  </div>
                  <label v-for="root in entry.mergeHint.extraRoots" :key="'e:' + root" class="mgr-dir-line is-check">
                    <input type="checkbox" :checked="isExtraChecked(entry.item.id, root)"
                      @change="toggleExtra(entry.item.id, root, ($event.target as HTMLInputElement).checked)">
                    <span class="org-pill is-accent">新增候选</span>
                    <span class="mono truncate" :title="root">{{ root }}</span>
                  </label>
                  <div class="mgr-detail-actions">
                    <button class="send-btn" :disabled="merging" @click="confirmMergeEntry(entry)">
                      确认并入 {{ workspaceName(entry.mergeHint.targetWorkspace) }}
                    </button>
                  </div>
                </div>

                <div v-if="entry.remoteHint" class="mgr-detail-block">
                  <div class="mgr-detail-title">
                    {{ entry.remoteHint.kind === 'worktree' ? '关联工作树' : '同远端副本' }}
                    <template v-if="entry.remoteHint.remote"> · <span class="mono">{{ entry.remoteHint.remote }}</span></template>
                  </div>
                  <div class="mgr-dir-line">
                    <span class="org-pill is-ok">主仓库</span>
                    <span class="mono truncate">{{ entry.remoteHint.mainPath || '—' }}</span>
                    <span v-if="entry.remoteHint.mainWorkspaceName" class="org-muted">（{{ entry.remoteHint.mainWorkspaceName }}）</span>
                  </div>
                </div>

                <div class="mgr-detail-block">
                  <div class="mgr-detail-title">来源：{{ entry.item.sources.join(' / ') || '自动发现' }}</div>
                  <div v-for="root in entry.item.roots" :key="'r:' + root" class="mgr-dir-line">
                    <span class="dir-name">{{ nameOf(root) }}</span>
                    <span class="mono org-muted truncate" :title="root">{{ root }}</span>
                  </div>
                </div>
              </div>
            </div>
          </div>
          <div v-else class="org-empty">
            <Icon name="check"/>
            <strong>没有待处理的发现记录</strong>
            <span>后续在其他 Agent 打开的新项目会安静出现在这里。</span>
          </div>
        </template>

        <!-- Status 2: Workbench -->
        <template v-else-if="organizerTab === 'bench'">
          <div v-if="filteredBench.length" class="mgr-list">
            <div v-for="item in filteredBench" :key="item.id" class="mgr-row">
              <div class="mgr-main-btn is-static">
                <Icon :name="item.roots.length > 1 ? 'folderOpen' : 'folder'" class="mgr-folder"/>
                <span class="mgr-name truncate">{{ workspaceName(item) }}</span>
                <span class="org-pill">{{ spaceNameFor(item.id) }}</span>
                <span class="org-pill tabular">{{ item.roots.length }} 目录</span>
                <span v-if="includedCountByWs.get(item.id)" class="org-pill is-purple tabular">
                  已纳入 {{ includedCountByWs.get(item.id) }}
                </span>
              </div>
              <div class="mgr-ops">
                <button class="action-btn" @click="openWorkspaceRow(item.id)">打开</button>
                <button v-if="!savedIds.has(item.id) && prefs.organize.rules.newToInbox" class="action-btn" @click="removeFromWorkbench(item.id)">
                  移回发现
                </button>
                <button class="action-btn ghost-danger" @click="ignoreWorkspaceItem(item.id)">忽略</button>
              </div>
            </div>
          </div>
          <div v-else class="org-empty">
            <Icon name="folder"/>
            <strong>工作台暂无匹配的工作区</strong>
            <span>可在「发现」标签中挑选项目加入工作台。</span>
          </div>
        </template>

        <!-- Status 3: Included -->
        <template v-else-if="organizerTab === 'included'">
          <div v-if="filteredIncluded.length" class="mgr-list">
            <div v-for="entry in filteredIncluded" :key="entry.item.id" class="mgr-row">
              <div class="mgr-main-btn is-static">
                <AgentIcon v-if="itemAgents(entry.item)[0]" :agent="itemAgents(entry.item)[0]" :size="15"/>
                <Icon v-else name="folder" class="mgr-folder"/>
                <span class="mgr-name truncate">{{ workspaceName(entry.item) }}</span>
                <span class="org-pill is-purple truncate">已纳入 {{ entry.workspaceName }}</span>
                <span class="org-pill">{{ entry.auto ? '自动' : '手动' }}</span>
              </div>
              <div class="mgr-ops">
                <button class="action-btn" @click="promoteIncludedToWorkbench(entry.item.id)">放到工作台</button>
              </div>
            </div>
          </div>
          <div v-else class="org-empty">
            <Icon name="stack"/>
            <strong>暂无已纳入记录</strong>
            <span>{{ prefs.organize.rules.autoSubsume ? '目录已被工作台包含的原生记录会自动列在这里。' : '当前已关闭自动纳入，可在「整理规则」中开启。' }}</span>
          </div>
        </template>

        <!-- Status 4: Ignored -->
        <template v-else>
          <div v-if="filteredIgnored.length" class="mgr-list">
            <div v-for="entry in filteredIgnored" :key="entry.item.id" class="mgr-row">
              <div class="mgr-main-btn is-static">
                <AgentIcon v-if="itemAgents(entry.item)[0]" :agent="itemAgents(entry.item)[0]" :size="15"/>
                <Icon v-else name="folder" class="mgr-folder"/>
                <span class="mgr-name truncate">{{ workspaceName(entry.item) }}</span>
                <span class="org-pill" :class="entry.category === 'noise' ? 'is-warn' : ''">{{ entry.reason }}</span>
                <span class="org-muted mono truncate mgr-path">{{ entry.item.roots[0] }}</span>
              </div>
              <div class="mgr-ops">
                <button class="action-btn" @click="restoreWorkspaceItem(entry.item.id)">恢复</button>
              </div>
            </div>
          </div>
          <div v-else class="org-empty">
            <Icon name="check"/>
            <strong>当前筛选下没有已忽略记录</strong>
          </div>
        </template>
      </div>
    </div>
  </section>
</template>
