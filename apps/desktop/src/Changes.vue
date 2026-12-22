<script setup lang="ts">
import { computed, nextTick, watch } from 'vue'
import { nameOf, request, type Tree } from './bridge'
import { current, trees, repos, folded, select, selected, rows, refresh, incomplete, busy, toast, copy } from './workbench'
import { branchMenu, confirmAction, show } from './menu'
const expanded = computed(() => repos.value.some(r => !folded.has(r.id)))
const groups = ['冲突','未暂存','已暂存','未跟踪']
function toggle(key:string) {
  if (folded.has(key)) folded.delete(key)
  else folded.add(key)
}
function foldAll() {
  if (!expanded.value) folded.clear()
  else for (const r of repos.value) folded.add(r.id)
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
  <div class="mid-head">
    <strong>全部目录</strong><small>{{repos.length}} 个仓库</small>
    <span v-if="incomplete" class="warn" title="部分目录读取不完整">△</span>
    <button v-if="repos.length" class="link-btn push" @click="foldAll">{{expanded?'全部折叠':'全部展开'}}</button>
  </div>
  <div class="mid-body">
    <p class="empty" v-if="!repos.length">{{busy?'正在读取变更…':'没有 Git 仓库'}}</p>
    <div v-for="t in trees.filter(t=>!t.repo && t.error)" :key="t.root" class="warn">{{nameOf(t.root)}} · {{t.error}}</div>
    <div v-for="r in repos" :key="r.id" class="repo-block">
      <button class="repo-head" @click="toggle(r.id)" :title="r.members[0].root">
        <Icon :name="folded.has(r.id)?'fwd':'chevDown'"/><span class="truncate">{{nameOf(r.members[0].root)}}</span>
        <span v-if="folded.has(r.id)" class="branch-pill">{{r.members[0].branch}}</span>
        <span class="repo-badge push">{{r.count}}{{r.incomplete?'+':''}}</span>
      </button>
      <template v-if="!folded.has(r.id)">
        <div v-for="t in r.members.filter(t => !t.linked || t.changes.length || t.partial || t.error)" :key="t.root">
          <div v-if="t.missing" class="branch-row" :title="t.root"
            @contextmenu.prevent="show($event,[{title:'复制工作树路径',run:()=>copy(t.root)},{title:'移除失联工作树记录',run:()=>remove(t)}])">
            <span class="wt-badge">工作树</span><span class="wt-name">{{nameOf(t.root)}}</span>
            <small class="warn push">已失联</small><button class="trash-btn" title="移除失联工作树记录" @click="remove(t)"><Icon name="trash"/></button>
          </div>
          <template v-else>
            <button class="branch-row" :title="t.root" @click="toggle(t.root)" @contextmenu.prevent="branchMenu($event,t)">
              <Icon v-if="t.changes.length" :name="folded.has(t.root)?'fwd':'chevDown'"/>
              <span class="branch-pill" :class="{linked:t.linked,detached:t.branch.startsWith('分离')}" >
                <span class="truncate">{{t.linked?'工作树 · ':'当前 · '}}{{t.branch || nameOf(t.root)}}</span>
              </span>
              <span class="push">{{t.changes.length}}{{t.partial?'+':''}}</span>
            </button>
            <div v-if="t.error || t.partial" class="warn">{{t.error || '部分结果'}} <button @click="refresh()">重试</button></div>
            <template v-if="!folded.has(t.root)">
              <template v-for="group in groups" :key="group">
                <template v-if="t.changes.some(c=>c.group===group)">
                  <button class="group" @click="toggle(t.root+':'+group)">
                    <Icon :name="folded.has(t.root+':'+group)?'fwd':'chevDown'"/>{{group}} {{t.changes.filter(c=>c.group===group).length}}
                  </button>
                  <template v-if="!folded.has(t.root+':'+group)">
                    <button class="file-row change" v-for="change in t.changes.filter(c=>c.group===group)" :key="change.path"
                      :class="{'is-active':rows[selected]?.tree===t && rows[selected]?.change===change}" :title="change.path" @click="select({tree:t,change})">
                      <span class="file-left"><span class="truncate">{{nameOf(change.path)}}</span><span class="file-dir">{{change.path.slice(0,-nameOf(change.path).length)}}</span></span>
                      <span class="flag" :class="{'is-add':['A','?'].includes(change.status),danger:change.status==='D'}">{{change.status}}</span>
                    </button>
                  </template>
                </template>
              </template>
            </template>
          </template>
        </div>
      </template>
    </div>
  </div>
</template>
