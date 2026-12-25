<script setup lang="ts">
import IconButton from './IconButton.vue'
import { computed, nextTick, reactive, ref, watch } from 'vue'
import { confirmAction, show, workspaceMenu, type Action } from './menu'
import {
  current, workspaceRuns, matchesWorkspace, renameWorkspace, workspaceName, defaultSpace, discovering, moveSpace, moveWorkspace, openWorkspace, prefs,
  removeSpace, saveSpace, setWorkspaceSort, visibleSpaces, visibleWorkspaces, workspaces, draggingInboxId, addToWorkbench, mergeModal, search, searchDiscovered, type Space
} from './workbench'

const folded = reactive(new Set<string>())
const dialog = ref<HTMLDialogElement>()
const mode = ref<'增加空间' | '重命名空间' | '管理工作区'>('增加空间')
const spaceId = ref('')
const name = ref('')
const query = ref('')
const members = ref<string[]>([])
const duplicate = computed(() => prefs.spaces.some(s => s.id !== spaceId.value && s.name === name.value.trim()))
const candidates = computed(() => {
  const term = query.value.trim().toLowerCase()
  const owners = new Map<string, string>()
  for (const space of prefs.spaces) {
    for (const key of space.members) owners.set(key, space.name)
  }
  return workspaces.value.filter(w => matchesWorkspace(w, term))
    .map(item => ({ item, owner: owners.get(item.id) }))
})

async function edit(action: typeof mode.value, space?: Space) {
  mode.value = action
  spaceId.value = space?.id || crypto.randomUUID()
  name.value = space?.name || ''
  members.value = [...(space?.members || [])]
  query.value = ''
  await nextTick()
  dialog.value?.showModal()
  dialog.value?.querySelector<HTMLInputElement>('input')?.select()
}
function submit() {
  if (!name.value.trim() || duplicate.value) return
  saveSpace(spaceId.value, name.value.trim(), members.value)
  folded.delete(spaceId.value)
  dialog.value?.close()
}
function more(event: MouseEvent, group: typeof visibleSpaces.value[number], index: number) {
  const { space, sort } = group
  const actions: Action[] = [
    { title: '排序方式', icon: 'sort', submenu: [
      { title: '会话活动时间', icon: 'clock', checked: sort === 'activity', run: () => setWorkspaceSort('activity', space.id) },
      { title: '手动排序', icon: 'grip', checked: sort === 'manual', run: () => setWorkspaceSort('manual', space.id) }
    ] }
  ]
  if (space.id === defaultSpace) {
    const item = current.value
    if (item) actions.unshift({ title: '重命名当前工作区…', icon: 'compose', run: () => renameWorkspace(item) })
    actions.push({ title: '增加空间…', icon: 'plus', run: () => edit('增加空间') })
  } else {
    actions.unshift({ title: '重命名空间…', icon: 'compose', run: () => edit('重命名空间', space) })
    actions.push({ title: '管理工作区…', icon: 'folder', run: () => edit('管理工作区', space) })
  }
  if (index > 0) actions.push({ title: '上移', icon: 'up', run: () => moveSpace(space.id, -1) })
  if (index < prefs.spaces.length - 1) actions.push({ title: '下移', icon: 'chevDown', run: () => moveSpace(space.id, 1) })
  if (space.id !== defaultSpace) {
    actions.push({ title: '移除空间…', icon: 'trash', run: () => {
      const fallback = prefs.spaces.find(s => s.id === defaultSpace)!
      confirmAction('移除「' + space.name + '」？', '组内工作区将回到「' + fallback.name + '」，保留本地目录和文件。', () => {
        removeSpace(space.id)
        folded.delete(defaultSpace)
      })
    } })
  }
  show(event, actions, 204)
}

const dragging = ref<{ space: string; workspace?: string }>()
const dropTarget = ref<{ space: string; workspace: string; after: boolean }>()
const inboxDrop = ref<{ space: string; workspace: string }>()
function dragStart(event: DragEvent, space: string, workspace?: string) {
  dragging.value = { space, workspace }
  if (event.dataTransfer) {
    event.dataTransfer.setData('text/plain', workspace || space)
    event.dataTransfer.effectAllowed = 'move'
  }
}
function dragOver(event: DragEvent, space: string, index: number) {
  if (draggingInboxId.value) {
    const row = (event.target as HTMLElement).closest<HTMLElement>('.ws-row')
    const workspace = row?.dataset.id || ''
    event.preventDefault()
    inboxDrop.value = { space, workspace }
    return
  }
  const source = dragging.value
  if (!source) return
  const row = (event.target as HTMLElement).closest<HTMLElement>('.ws-row')
  const workspace = source.workspace ? row?.dataset.id || '' : ''
  if (workspace === source.workspace || (!workspace && space === source.space)) {
    dropTarget.value = undefined
    return
  }
  event.preventDefault()
  const rect = row?.getBoundingClientRect()
  const after = source.workspace
    ? !!rect && event.clientY > rect.top + rect.height / 2
    : index > prefs.spaces.findIndex(s => s.id === source.space)
  dropTarget.value = { space, workspace, after }
}
function dragLeave(event: DragEvent) {
  const container = event.currentTarget as HTMLElement
  if (!container.contains(event.relatedTarget as Node | null)) {
    dropTarget.value = undefined
    inboxDrop.value = undefined
  }
}
function dragEnd() {
  dragging.value = undefined
  dropTarget.value = undefined
  inboxDrop.value = undefined
}
function drop(space: string, index: number) {
  if (draggingInboxId.value && inboxDrop.value?.space === space) {
    const inboxId = draggingInboxId.value
    const targetWs = inboxDrop.value.workspace
    draggingInboxId.value = ''
    inboxDrop.value = undefined
    if (targetWs) {
      mergeModal.value = { kind: 'drop', sourceId: inboxId, targetId: targetWs }
    } else {
      addToWorkbench(inboxId, space)
      folded.delete(space)
    }
    return
  }
  const source = dragging.value
  const target = dropTarget.value
  dragEnd()
  if (!source || target?.space !== space) return
  if (source.workspace) {
    moveWorkspace(source.workspace, target.workspace, target.after, space)
    folded.delete(space)
  } else {
    const from = prefs.spaces.findIndex(s => s.id === source.space)
    moveSpace(source.space, index - from, true)
  }
}
watch(current, async item => {
  const group = visibleSpaces.value.find(g => item && g.items.includes(item))
  if (!group) return
  folded.delete(group.space.id)
  await nextTick()
  document.querySelector('.ws-item.is-active')?.scrollIntoView({ block: 'nearest' })
})
</script>

<template>
  <div class="sidebar-list ws-list">
    <section v-for="(group,index) in visibleSpaces" :key="group.space.id" class="ws-space"
      :class="{'is-drop-space': inboxDrop?.space === group.space.id && !inboxDrop.workspace}"
      @dragover="dragOver($event,group.space.id,index)" @drop.prevent="drop(group.space.id,index)"
      @dragleave="dragLeave">
      <div class="ws-heading" :class="{
        'is-dragging':dragging?.space===group.space.id && !dragging.workspace,
        'is-drop-before':dropTarget?.space===group.space.id && !dropTarget.workspace && !dropTarget.after,
        'is-drop-after':dropTarget?.space===group.space.id && !dropTarget.workspace && dropTarget.after
      }">
        <button class="space-toggle" :draggable="visibleSpaces.length>1"
          @dragstart="dragStart($event,group.space.id)" @dragend="dragEnd" :aria-expanded="!folded.has(group.space.id)"
          @click="folded.has(group.space.id) ? folded.delete(group.space.id) : folded.add(group.space.id)">
          <Icon :name="folded.has(group.space.id) ? 'fwd' : 'chevDown'"/>
          <span class="truncate">{{group.space.name}}</span><span>{{group.items.length}}</span>
        </button>
        <span v-if="inboxDrop?.space === group.space.id && !inboxDrop.workspace" class="drop-hint">松手加入</span>
        <button v-else class="icon-btn" :aria-label="group.space.name+'更多操作'" :title="group.space.name+'更多操作'"
          @click="more($event,group,index)"><Icon name="more"/></button>
      </div>
      <template v-if="!folded.has(group.space.id)">
        <div v-for="w in group.items" :key="w.id" class="ws-row" :data-id="w.id" @contextmenu.prevent="workspaceMenu($event,w)">
          <button class="ws-item"
            :class="{
              'is-active':w.id===current?.id,
              'is-dragging':dragging?.workspace===w.id,
              'is-drop-before':dropTarget?.workspace===w.id && !dropTarget.after,
              'is-drop-after':dropTarget?.workspace===w.id && dropTarget.after,
              'is-drop-merge':inboxDrop?.workspace===w.id
            }"
            draggable="true"
            :title="[...w.sources,...w.roots].join('\n')"
            @dragstart="dragStart($event,group.space.id,w.id)"
            @dragend="dragEnd"
            @click="w.id!==current?.id && openWorkspace(w)">
            <span class="ws-item-left"><Icon :name="w.roots.length>1?'folderOpen':'folder'"/><span class="ws-item-name">{{ workspaceName(w) }}</span></span>
            <span v-if="workspaceRuns.has(w.id)" class="run-count" :class="{waiting:workspaceRuns.get(w.id)?.waiting}"
              :aria-label="workspaceRuns.get(w.id)?.count+' 条活跃会话'"
              :title="workspaceRuns.get(w.id)?.waiting?'有会话等待处理':'运行中的会话'">{{workspaceRuns.get(w.id)?.count}}</span>
            <span v-else class="ws-count" :aria-label="w.roots.length+' 个目录'">{{ w.roots.length }}</span>
          </button>
          <button class="icon-btn ws-more" :aria-label="workspaceName(w)+' 的更多操作'" title="更多操作"
            @click="workspaceMenu($event,w)"><Icon name="more"/></button>
        </div>
        <IconButton v-if="group.space.id!==defaultSpace && !group.space.members.length" class="space-add"
          icon="plus" label="添加工作区" @click="edit('管理工作区',group.space)"/>
      </template>
    </section>
    <section v-if="search.trim() && searchDiscovered.length" class="ws-space">
      <div class="ws-heading">
        <span class="ws-heading-left"><span>发现</span><span class="tabular">{{ searchDiscovered.length }}</span></span>
      </div>
      <div v-for="item in searchDiscovered" :key="'disc:' + item.id" class="ws-row">
        <button class="ws-item" :class="{'is-active': item.id === current?.id}"
          :title="[...item.sources, ...item.roots].join('\n')"
          @click="item.id !== current?.id && openWorkspace(item)">
          <span class="ws-item-left"><Icon :name="item.roots.length > 1 ? 'folderOpen' : 'folder'"/><span class="ws-item-name">{{ workspaceName(item) }}</span></span>
          <span class="ws-count" :aria-label="item.roots.length + ' 个目录'">{{ item.roots.length }}</span>
        </button>
        <button class="icon-btn ws-more" title="加入工作台" aria-label="加入工作台"
          @click.stop="addToWorkbench(item.id)"><Icon name="plus"/></button>
      </div>
    </section>
    <p v-if="!visibleWorkspaces.length && !searchDiscovered.length" class="empty">{{ discovering ? '正在发现工作区…' : '未找到工作区' }}</p>
  </div>
  <dialog ref="dialog" class="space-dialog">
    <form @submit.prevent="submit">
      <h2>{{mode}}</h2>
      <input v-if="mode!=='管理工作区'" required aria-label="分组名称" placeholder="输入名称" v-model="name">
      <small v-if="duplicate" class="warn">名称已使用</small>
      <template v-if="mode!=='重命名空间'">
        <div class="flex"><strong>{{mode==='增加空间' ? '选择工作区' : name}}</strong><small class="push">已选 {{members.length}}</small></div>
        <input type="search" aria-label="搜索可选工作区" placeholder="搜索名称或目录" v-model="query">
        <div class="space-choices">
          <label v-for="{item,owner} in candidates" :key="item.id" :title="item.roots.join('\n')">
            <input type="checkbox" :value="item.id" v-model="members">
            <span class="grow"><span class="truncate">{{workspaceName(item)}}</span>
              <small class="truncate">{{item.sources.join(' / ')}} · {{item.roots.join(' · ')}}</small>
            </span>
            <small v-if="owner && owner!==name" class="truncate">{{owner}}</small>
          </label>
          <p v-if="!candidates.length" class="empty">未找到工作区</p>
        </div>
        <small>勾选后会将工作区从原分组移到这里。</small>
      </template>
      <footer>
        <button type="button" class="action-btn" @click="dialog?.close()">取消</button>
        <button class="send-btn" :disabled="!name.trim() || duplicate">{{mode==='增加空间' ? '创建' : '保存'}}</button>
      </footer>
    </form>
  </dialog>
</template>
