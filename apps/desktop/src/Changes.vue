<script setup lang="ts">
import IconButton from './IconButton.vue'
import { computed, nextTick, watch } from 'vue'
import ChangeNodes from './ChangeNodes.vue'
import FileIcon from './FileIcon.vue'
import { changeTree } from './changeTree'
import { nameOf, request, type Tree } from './bridge'
import { current, trees, repos, folded, select, selected, rows, refresh, incomplete, busy, toast, copy, prefs, toggleChange, toggleChangeView } from './workbench'
import { branchMenu, confirmAction, show } from './menu'
const expanded = computed(() => repos.value.some(r => !folded.has(r.id)))
const groups = ['冲突','未暂存','已暂存','未跟踪']
function isDetached(tree:Tree) {
  return tree.branch.startsWith('分离')
}
function branchLabel(tree:Tree) {
  if (!tree.branch) return nameOf(tree.root)
  if (isDetached(tree)) return tree.branch.replace(/^分离\s*HEAD(?:\s*·\s*)?/, '') || 'HEAD'
  return tree.branch
}
function isActiveRepo(repoId:string) {
  return rows.value[selected.value]?.tree.repo === repoId
}
function hasWorktrees(repo:{members:Tree[]}) {
  return repo.members.some(tree => tree.linked)
}
function foldAll() {
  folded.clear()
  if (!expanded.value) return
  for (const r of repos.value) folded.add(r.id)
}
function nodesFor(tree:Tree, group:string) {
  return changeTree(tree.changes
    .filter(change => change.group === group)
    .map(change => ({tree, change})))
}
function remove(tree:Tree) {
  const id = current.value!.id
  confirmAction('移除失联工作树记录？', '将从 Git 仓库中移除以下失联登记\n'+tree.root, async () => {
    await request('remove', id, {path:tree.root})
    if (current.value?.id===id) await refresh()
    toast('已移除失联工作树记录')
  })
}
watch(selected, () => nextTick(() => document.querySelector('.change.is-active')?.scrollIntoView({block:'nearest'})),{immediate:true})
</script>
<template>
  <div class="mid-head icon-bar">
    <strong>全部目录</strong><small>{{repos.length}} 个仓库</small>
    <span v-if="incomplete" class="warn" title="部分目录读取不完整">△</span>
    <div class="icon-bar push">
      <button class="icon-btn head-icon-btn" :aria-label="prefs.changeView==='tree'?'列表形式查看 · 点击切换为平铺':'平铺形式查看 · 点击切换为列表'"
        :title="prefs.changeView==='tree'?'列表形式查看 · 点击切换为平铺':'平铺形式查看 · 点击切换为列表'"
        :aria-pressed="prefs.changeView==='tree'" @click="toggleChangeView"><Icon :name="prefs.changeView==='tree'?'tree':'list'"/></button>
      <button v-if="repos.length" class="icon-btn head-icon-btn" :title="expanded?'全部折叠':'全部展开'" :aria-label="expanded?'全部折叠':'全部展开'" @click="foldAll">
        <Icon :name="expanded?'collapseAll':'expandAll'"/>
      </button>
    </div>
  </div>
  <div class="mid-body changes-body">
    <p class="empty" v-if="!repos.length">{{busy?'正在读取变更…':'没有 Git 仓库'}}</p>
    <div v-for="t in trees.filter(t=>!t.repo && t.error)" :key="t.root" class="warn">{{nameOf(t.root)}} · {{t.error}}</div>
    <section v-for="r in repos" :key="r.id" class="repo-block"
      :class="{'has-changes':r.count>0||r.incomplete,'is-folded':folded.has(r.id),'is-active-repo':isActiveRepo(r.id)}">
      <div class="repo-head" :title="r.members[0].root">
        <button class="repo-main" type="button" @click="toggleChange(r.id)">
          <Icon :name="folded.has(r.id)?'fwd':'chevDown'" class="repo-chev"/>
          <span class="repo-name truncate">{{nameOf(r.members[0].root)}}</span>
          <template v-if="!hasWorktrees(r) && r.members[0].branch">
            <span class="wt-tag is-current">当前</span>
            <span v-if="isDetached(r.members[0])" class="wt-tag is-detached-sub">分离</span>
            <span class="wt-branch truncate">{{branchLabel(r.members[0])}}</span>
          </template>
          <span v-else-if="folded.has(r.id) && r.members[0].branch" class="branch-pill repo-branch"
            :class="{detached:isDetached(r.members[0])}">{{r.members[0].branch}}</span>
        </button>
        <div class="row-actions push">
          <template v-if="!hasWorktrees(r) && (r.members[0].error || r.members[0].partial)">
            <span class="row-warn" :title="r.members[0].error || '部分结果'">
              <span class="row-warn-text">{{r.members[0].error || '部分结果'}}</span>
            </span>
            <IconButton class="row-warn-btn" icon="refresh" label="重试" @click="refresh()"/>
          </template>
          <span class="repo-badge" :class="{'is-zero':!r.count && !r.incomplete}">{{r.count}}{{r.incomplete?'+':''}}</span>
        </div>
      </div>
      <div v-if="!folded.has(r.id)" class="repo-sections">
        <div v-for="t in r.members.filter(t => !t.linked || t.changes.length || t.partial || t.error)" :key="t.root"
          class="wt-section"
          :class="{'is-linked':t.linked,'is-primary':!t.linked,'is-detached':isDetached(t),'is-missing':t.missing,'is-inline':!hasWorktrees(r)}">
          <template v-if="hasWorktrees(r)">
            <div v-if="t.missing" class="branch-row" :title="t.root"
              @contextmenu.prevent="show($event,[{title:'复制工作树路径',run:()=>copy(t.root)},{title:'移除失联工作树记录',run:()=>remove(t)}])">
              <span class="wt-tag is-missing">工作树</span>
              <span class="wt-name truncate">{{nameOf(t.root)}}</span>
              <small class="warn push">已失联</small>
              <button class="trash-btn" title="移除失联工作树记录" @click="remove(t)"><Icon name="trash"/></button>
            </div>
            <div v-else class="branch-row" :class="{'is-collapsible':t.changes.length>0}" :title="t.root"
              @contextmenu.prevent="branchMenu($event,t)">
              <button class="branch-main" type="button" @click="t.changes.length && toggleChange(t.root)">
                <Icon v-if="t.changes.length" :name="folded.has(t.root)?'fwd':'chevDown'" class="wt-chev"/>
                <span class="wt-tag" :class="t.linked ? 'is-linked' : 'is-current'">{{t.linked?'工作树':'当前'}}</span>
                <span v-if="isDetached(t)" class="wt-tag is-detached-sub">分离</span>
                <span class="wt-branch truncate">{{branchLabel(t)}}</span>
              </button>
              <div class="row-actions push" @contextmenu.stop>
                <template v-if="t.error || t.partial">
                  <span class="row-warn" :title="t.error || '部分结果'">
                    <span class="row-warn-text">{{t.error || '部分结果'}}</span>
                  </span>
                  <IconButton class="row-warn-btn" icon="refresh" label="重试" @click="refresh()"/>
                </template>
                <span class="wt-count" :class="{'is-zero':!t.changes.length && !t.partial}">{{t.changes.length}}{{t.partial?'+':''}}</span>
              </div>
            </div>
          </template>
          <div v-if="!t.missing && !folded.has(t.root) && t.changes.length" class="wt-changes">
            <template v-for="group in groups" :key="group">
              <template v-if="t.changes.some(c=>c.group===group)">
                <button class="group" @click="toggleChange(t.root+':'+group)">
                  <Icon :name="folded.has(t.root+':'+group)?'fwd':'chevDown'" class="grp-chev"/>
                  <span>{{group}}</span>
                  <span class="grp-count">{{t.changes.filter(c=>c.group===group).length}}</span>
                </button>
                <template v-if="!folded.has(t.root+':'+group) && prefs.changeView==='tree'">
                  <ChangeNodes :nodes="nodesFor(t,group)" :scope="t.root+':'+group"/>
                </template>
                <template v-else-if="!folded.has(t.root+':'+group)">
                  <button class="file-row change" v-for="change in t.changes.filter(c=>c.group===group)" :key="change.path"
                    :class="{'is-active':rows[selected]?.tree===t && rows[selected]?.change===change}" :title="change.path" @click="select({tree:t,change})">
                    <span class="file-left"><FileIcon :name="nameOf(change.path)"/><span class="truncate">{{nameOf(change.path)}}</span><span class="file-dir">{{change.path.slice(0,-nameOf(change.path).length)}}</span></span>
                    <span class="flag" :class="{'is-add':['A','?'].includes(change.status),danger:change.status==='D'}">{{change.status}}</span>
                  </button>
                </template>
              </template>
            </template>
          </div>
        </div>
      </div>
    </section>
  </div>
</template>
