<script setup lang="ts">
import { computed, nextTick, onMounted, ref, watch } from 'vue'
import { connectTurns } from './turns'
import PopupMenu from './PopupMenu.vue'
import WorkspaceGroups from './WorkspaceGroups.vue'
import FilterPopover from './FilterPopover.vue'
import WorkspaceView from './WorkspaceView.vue'
import Settings from './Settings.vue'
import Onboarding from './Onboarding.vue'
import Organizer from './Organizer.vue'
import { ageLabel } from './organizer'
import { init, workspaces, benchWorkspaces, search, current, settings, discovering, discoveryError, notice, toastUndo, runToastUndo, busy,
  directoryFilter, directoryOptions, sourceFilter, sourceOptions, clearWorkspaceFilters,
  organized, organizerMode, openOrganizer, closeOrganizer, finishOnboarding, inboxOpen, draggingInboxId,
  addToWorkbench, ignoreWorkspaceItem, mergeModal, mergeIntoExistingWorkspace, prefs, toast,
  adjustZoom, setZoom, ZOOM_STEP,
  workspaceName, renaming, saveWorkspaceName, edit, editing, save, choose, discover, refresh, step, tab, tabs, where, move } from './workbench'
import { show, perform, menu, confirmation } from './menu'

const box = ref<HTMLInputElement>()
const dialog = ref<HTMLDialogElement>()
const sidebarWidth = ref(244)
function resizeSidebar(event: PointerEvent) {
  const grip = event.target as HTMLElement
  grip.setPointerCapture(event.pointerId)
  grip.onpointermove = e => sidebarWidth.value = Math.max(220,Math.min(320,e.clientX))
  grip.onlostpointercapture = () => grip.onpointermove = null
}
const hasFilters = computed(() => directoryFilter.value !== '全部' || sourceFilter.value !== '全部')
const additions = computed(() => workspaces.value.map(w => ({
  ...w, roots:w.roots.filter(r => !editing.value?.roots.includes(r))
})).filter(w => w.roots.length))
function merge(event: Event) {
  const select = event.target as HTMLSelectElement
  const added = additions.value.find(w => w.id === select.value)
  if (added) editing.value!.roots.push(...added.roots)
  select.value = ''
}
function reorder(index:number, to:number) {
  const paths = editing.value!.roots
  paths.splice(to,0,...paths.splice(index,1))
}
function keydown(event: KeyboardEvent) {
  if (event.isComposing || document.querySelector('dialog[open]')) return
  const key = event.key.toLowerCase()
  if (key === 'escape') {
    if (menu.value) menu.value = undefined
    else if (settings.value) settings.value = ''
    else if (organizerMode.value === 'onboarding') finishOnboarding()
    else if (organizerMode.value) closeOrganizer()
    return
  }
  if (event.metaKey || event.ctrlKey) {
    if (key === '=' || key === '+') adjustZoom(ZOOM_STEP)
    else if (key === '-' || key === '_') adjustZoom(-ZOOM_STEP)
    else if (key === '0') void setZoom(1)
    else if (key === ',') settings.value = '常规'
    else if (key === 'k') {
      settings.value = ''
      nextTick(() => box.value?.select())
    } else if (key === 'o') perform(choose)
    else if (key === 'r') event.shiftKey ? discover() : refresh()
    else if (key === '[' && settings.value) settings.value = ''
    else if (!settings.value && (key === '[' || key === ']')) move(key === ']')
    else if (current.value && /^[1-4]$/.test(key)) {
      settings.value = ''
      tab(tabs[Number(key)-1])
    } else return
    event.preventDefault()
  } else if (!settings.value && !menu.value && where.tab === '变更' &&
    !(event.target as HTMLElement).closest('input,textarea,select') && ['j','k'].includes(key)) {
    step(key === 'j' ? 1 : -1)
  }
}
watch([editing, confirmation, renaming, mergeModal], async () => {
  await nextTick()
  if (editing.value || confirmation.value || renaming.value || mergeModal.value) {
    dialog.value?.showModal()
    if (renaming.value) dialog.value?.querySelector('input')?.select()
  }
  else dialog.value?.close()
})
function cancel() {
  editing.value = undefined
  confirmation.value = undefined
  renaming.value = undefined
  mergeModal.value = undefined
}
const mergeSource = computed(() =>
  mergeModal.value ? workspaces.value.find(w => w.id === mergeModal.value!.sourceId) : undefined
)
const mergeTarget = computed(() =>
  mergeModal.value?.targetId ? workspaces.value.find(w => w.id === mergeModal.value!.targetId) : undefined
)
const mergeCandidates = computed(() =>
  mergeModal.value ? benchWorkspaces.value.filter(w => w.id !== mergeModal.value!.sourceId) : []
)
async function confirmMerge(targetId: string) {
  const source = mergeSource.value
  const target = workspaces.value.find(w => w.id === targetId)
  mergeModal.value = undefined
  if (!source || !target) return
  try {
    await mergeIntoExistingWorkspace([source.id], target)
  } catch (error) {
    toast(String(error))
  }
}
function inboxDragStart(event: DragEvent, id: string) {
  draggingInboxId.value = id
  if (event.dataTransfer) {
    event.dataTransfer.setData('text/plain', id)
    event.dataTransfer.effectAllowed = 'move'
  }
}
function inboxDragEnd() {
  draggingInboxId.value = ''
}
function confirmNow() {
  const action = confirmation.value!.run
  cancel()
  perform(action)
}
const saving = ref(false)
async function submit() {
  if (saving.value) return
  saving.value = true
  try { await save() } finally { saving.value = false }
}
onMounted(() => {
  window.__TAURI__.event.listen('menu-action', ({payload}) => {
    if (payload === 'zoomIn') return adjustZoom(ZOOM_STEP)
    if (payload === 'zoomOut') return adjustZoom(-ZOOM_STEP)
    if (payload === 'zoomReset') return void setZoom(1)
    const keys: Record<string,string> = { settings:',',open:'o',scan:'r',changes:'1',sessions:'2',overview:'3',files:'4',search:'k',refresh:'r' }
    if (keys[payload]) keydown(new KeyboardEvent('keydown',{key:keys[payload],metaKey:true,shiftKey:payload==='scan'}))
    if (where.tab==='变更' && !settings.value && !document.querySelector('dialog[open]')) {
      if (payload==='next') step(1)
      if (payload==='previous') step(-1)
    }
  })
  window.addEventListener('keydown', keydown)
  window.addEventListener('focus', () => {
    if (current.value && !editing.value && !busy.value) refresh()
  })
  window.addEventListener('pointerdown', event => {
    if (!(event.target as HTMLElement).closest('.popup')) menu.value = undefined
  })
  void connectTurns().catch(() => {})
  return init()
})
</script>

<template>
  <div class="window" :style="{'--sidebar':sidebarWidth+'px'}">
    <div class="progress-line" :class="{'is-active':discovering || busy}"></div>
    <div class="accent-hairline"></div>
    <Settings v-if="settings" />
    <Onboarding v-else-if="organizerMode === 'onboarding'" />
    <Organizer v-else-if="organizerMode === 'manage'" />
    <aside v-show="!settings && !organizerMode" class="sidebar">
      <div class="sidebar-chrome" data-tauri-drag-region><small>MAPPO</small></div>
      <div class="sidebar-search-row icon-bar">
        <div class="search-box"><Icon name="search" />
          <input ref="box" placeholder="搜索工作区" v-model="search">
          <button v-if="search" aria-label="清空搜索" @click="search=''"><Icon name="xmark"/></button>
        </div>
        <FilterPopover label="筛选工作区" :active="hasFilters" @clear="clearWorkspaceFilters">
          <div role="group" aria-label="目录数量">
            <small>目录数量</small>
            <div class="ws-filter-grid">
              <button v-for="option in directoryOptions" :key="option" class="agent-filter-btn"
                :aria-pressed="directoryFilter===option" @click="directoryFilter=option">{{ option }}</button>
            </div>
          </div>
          <div role="group" aria-label="工作区来源">
            <small>工作区来源</small>
            <div class="ws-filter-grid">
              <button v-for="option in sourceOptions" :key="option" class="agent-filter-btn"
                :aria-pressed="sourceFilter===option" @click="sourceFilter=option">{{ option }}</button>
            </div>
          </div>
        </FilterPopover>
        <button class="icon-btn" aria-label="导入工作区" title="导入工作区" @click="show($event, [
          {title:'选择多个目录…',run:choose},
          ...(current ? [{title:'设置当前工作区…',run:()=>edit(current!)}] : [])
        ])"><Icon name="plus"/></button>
        <button class="icon-btn" aria-label="重新扫描" title="重新扫描" :class="{'is-spinning':discovering}" :disabled="discovering" @click="discover(false)"><Icon name="refresh"/></button>
      </div>
      <div v-if="hasFilters" class="active-chips ws-chips">
        <button v-if="directoryFilter!=='全部'" class="chip" @click="directoryFilter='全部'">{{ directoryFilter }}<Icon name="xmark"/></button>
        <button v-if="sourceFilter!=='全部'" class="chip" @click="sourceFilter='全部'">{{ sourceFilter }}<Icon name="xmark"/></button>
      </div>
      <WorkspaceGroups/>
      <p v-if="discoveryError" class="warn">{{ discoveryError }}</p>
      <div v-if="prefs.organize.rules.newToInbox" class="inbox-dock">
        <div class="inbox-bar">
          <button class="footer-btn inbox-trigger" @click="openOrganizer('discovered')">
            <Icon name="inbox"/>
            <span>发现</span>
            <span class="inbox-badge tabular" :class="{'is-zero': !organized.discovered.length}">{{ organized.discovered.length }}</span>
          </button>
          <div class="icon-bar">
            <button class="icon-btn" title="管理发现" aria-label="管理发现" @click="openOrganizer('discovered')">
              <Icon name="sliders"/>
            </button>
            <button class="icon-btn" :title="inboxOpen ? '收起' : '展开'" :aria-label="inboxOpen ? '收起' : '展开'"
              :disabled="!organized.discovered.length" @click="inboxOpen = !inboxOpen">
              <Icon :name="inboxOpen ? 'chevDown' : 'fwd'"/>
            </button>
          </div>
        </div>
        <div v-if="inboxOpen && organized.discovered.length" class="inbox-drawer">
          <div class="inbox-tip">拖到上方空间可加入工作台，拖到工作区行可并入</div>
          <div v-for="entry in organized.discovered.slice(0, 6)" :key="entry.item.id"
            class="inbox-row" draggable="true" :class="{'is-dragging': draggingInboxId === entry.item.id}"
            @dragstart="inboxDragStart($event, entry.item.id)" @dragend="inboxDragEnd">
            <div class="inbox-row-main">
              <span class="inbox-row-name truncate">{{ workspaceName(entry.item) }}</span>
              <span class="inbox-row-meta truncate">{{ entry.item.sources.join(' / ') }} · {{ entry.item.roots.length }} 目录</span>
            </div>
            <span class="inbox-row-age tabular">{{ ageLabel(entry.latestTs ? new Date(entry.latestTs).toISOString() : entry.item.activity) }}</span>
            <div class="inbox-row-ops icon-bar">
              <button class="mini-op ok" title="加入工作台" aria-label="加入工作台" @click="addToWorkbench(entry.item.id)"><Icon name="check"/></button>
              <button class="mini-op merge" title="并入工作区…" aria-label="并入工作区" @click="mergeModal = { kind: 'record', sourceId: entry.item.id }"><Icon name="merge"/></button>
              <button class="mini-op del" title="忽略" aria-label="忽略" @click="ignoreWorkspaceItem(entry.item.id)"><Icon name="xmark"/></button>
            </div>
          </div>
          <button v-if="organized.discovered.length > 6" class="link-btn inbox-more" @click="openOrganizer('discovered')">
            查看全部 {{ organized.discovered.length }} 项 →
          </button>
        </div>
      </div>
      <div class="sidebar-footer">
        <button class="footer-btn" :class="{'is-active':settings}" title="设置（⌘ / Ctrl + ,）" @click="settings='常规'">
          <Icon name="gear"/>设置
        </button>
      </div>
    </aside>
    <div v-show="!settings && !organizerMode" class="grip sidebar-grip" @pointerdown="resizeSidebar"></div>
    <div v-show="!settings && !organizerMode" class="main-card">
      <WorkspaceView v-if="current" :key="current.id"/>
      <div v-else class="empty" data-tauri-drag-region>
        <span v-if="discovering">正在读取本机工作区…</span>
        <button v-else class="send-btn" @click="choose">打开目录…</button>
      </div>
    </div>
    <PopupMenu v-if="menu" :actions="menu.actions"
      :style="{left:menu.x+'px',top:menu.y+'px',width:(menu.width||274)+'px'}"/>
    <div class="toast" :class="{'is-show':notice}" role="status">
      <span>{{notice}}</span>
      <button v-if="toastUndo" class="toast-undo" @click="runToastUndo">撤销</button>
    </div>
    <dialog ref="dialog" :class="{'space-dialog': renaming || mergeModal}" @cancel.prevent="cancel">
      <template v-if="mergeModal && mergeSource">
        <template v-if="mergeModal.kind === 'drop' && mergeTarget">
          <h2>并入「{{ workspaceName(mergeTarget) }}」？</h2>
          <p>将「<strong>{{ workspaceName(mergeSource) }}</strong>」（{{ mergeSource.roots.length }} 个目录）并入「{{ workspaceName(mergeTarget) }}」，并纳入原记录。不会修改磁盘文件或 Agent 配置。</p>
          <footer>
            <button type="button" class="action-btn" @click="cancel">取消</button>
            <button type="button" class="send-btn" @click="confirmMerge(mergeTarget.id)">并入并纳入</button>
          </footer>
        </template>
        <template v-else>
          <h2>将「{{ workspaceName(mergeSource) }}」并入工作区</h2>
          <p>会把目录追加到目标工作区，并纳入原记录。历史会话仍按目录保留。</p>
          <div class="merge-choices">
            <button v-for="cand in mergeCandidates" :key="cand.id" type="button" class="merge-choice" @click="confirmMerge(cand.id)">
              <span class="truncate">{{ workspaceName(cand) }}</span>
              <small class="tabular">{{ cand.roots.length }} 目录</small>
            </button>
          </div>
          <footer><button type="button" class="action-btn" @click="cancel">取消</button></footer>
        </template>
      </template>
      <form v-if="renaming" @submit.prevent="saveWorkspaceName">
        <h2>重命名工作区</h2>
        <input autofocus required aria-label="工作区名称" placeholder="工作区名称" v-model="renaming.name">
        <small>仅在 Mappo 中显示</small>
        <footer>
          <button v-if="renaming.name!==renaming.item.name" type="button" class="link-btn restore-name"
            :title="renaming.item.name" @click="renaming.name=renaming.item.name">恢复原名</button>
          <button type="button" class="action-btn" @click="cancel">取消</button>
          <button class="send-btn" :disabled="!renaming.name.trim()">保存</button>
        </footer>
      </form>
      <template v-if="confirmation">
        <h2>{{confirmation.title}}</h2><p>{{confirmation.detail}}</p>
        <footer><button class="action-btn" autofocus @click="cancel">取消</button><button class="action-btn danger" @click="confirmNow">确认</button></footer>
      </template>
      <form v-if="editing" @submit.prevent="submit">
        <h2>工作区设置</h2>
        <input required autofocus placeholder="工作区名称" v-model="editing.name">
        <div class="root-list">
          <div v-for="(root,i) in editing.roots" :key="root" class="flex">
            <Icon name="folder"/><span class="truncate grow" :title="root">{{root}}</span>
            <button type="button" class="link-btn" v-if="i" @click="reorder(i,0)">设为主目录</button>
            <small v-else>主目录</small>
            <button type="button" :disabled="!i" @click="reorder(i,i-1)" title="上移">↑</button>
            <button type="button" :disabled="i===editing.roots.length-1" @click="reorder(i,i+1)" title="下移">↓</button>
            <button type="button" title="移除目录" @click="editing.roots.splice(i,1)"><Icon name="xmark"/></button>
          </div>
        </div>
        <footer>
          <button type="button" class="action-btn" @click="choose">添加目录…</button>
          <select @change="merge" aria-label="合并已有工作区"><option value="">合并已有工作区</option>
            <option v-for="w in additions" :key="w.id" :value="w.id">{{ workspaceName(w) }} · {{ w.sources.join(' / ') }} · 添加 {{ w.roots.length }} 个目录</option>
          </select>
          <button type="button" class="action-btn push" @click="cancel">取消</button>
          <button class="send-btn" :disabled="saving || !editing.name.trim() || !editing.roots.length">保存</button>
        </footer>
        <p class="warn" v-if="notice">{{notice}}</p>
      </form>
    </dialog>
  </div>
</template>
