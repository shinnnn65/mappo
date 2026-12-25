<script setup lang="ts">
import { computed, ref } from 'vue'
import { nameOf } from './bridge'
import AgentIcon from './AgentIcon.vue'
import { browse, workspaceName, current, repos, rows, reveal, select, tab, treeAt, organized, openOrganizer, promoteIncludedToWorkbench } from './workbench'
import { branchMenu, pathMenu, treeMenu } from './menu'
const filtered = ref(false)
const includedOpen = ref(false)
const includedSources = computed(() =>
  current.value ? organized.value.included.filter(entry => entry.workspaceId === current.value!.id) : []
)
const entries = computed(() => current.value!.roots.map(path => {
  const tree = treeAt(path)
  const repo = repos.value.find(r => r.id === tree?.repo)
  const first = rows.value.find(r => r.tree.repo===repo?.id)
  return {path,tree,repo,first}
}).filter(item => !filtered.value || item.repo?.count))
</script>
<template>
  <div class="ov-scroll view-fade">
    <div class="ov-col">
      <div class="ov-hero">
        <div class="grow">
          <h2>工作区概览</h2>
          <p>{{workspaceName(current)}} · {{current?.roots.length}} 个目录 · {{repos.length}} 个仓库 ·
            <button class="link-btn" @click="tab('变更')">{{rows.length}} 项变更</button><template v-if="includedSources.length"> · 已纳入 {{includedSources.length}} 条原生来源</template></p>
          <div class="src-pills">
            <span v-for="source in current?.sources" :key="source" class="src-pill">{{source}}</span>
            <button v-if="current?.workspaceFile" class="src-pill is-file" :title="current.workspaceFile" @click="reveal('','','source')">
              <Icon name="doc"/>{{nameOf(current.workspaceFile)}}
            </button>
            <button class="src-pill is-file" @click="openOrganizer('discovered')">管理发现</button>
          </div>
        </div>
              <svg class="line-art" viewBox="0 0 152 74" aria-hidden="true">
                <rect class="art-box" x="12" y="18" width="52" height="36" rx="5"/>
                <path class="art-line" d="M22 30h24M22 38h18M22 46h28"/>
                <path class="art-line" d="M6 58h64"/>
                <path class="art-cable" d="M64 36 C 82 36, 84 39, 100 39" fill="none"/>
                <rect class="art-box" x="100" y="24" width="42" height="30" rx="8"/>
                <circle class="art-node" cx="122" cy="39" r="3.5"/>
              </svg>

      </div>
      <div class="seg">
        <button v-for="(name,i) in ['全部目录','仅看变更']" :key="name" :class="{'is-active':filtered===!!i}" @click="filtered=!!i">{{name}}</button>
      </div>
      <div class="ov-table">
        <div class="ov-row is-head"><span>目录</span><span>当前分支</span><span>仓库变更</span><span>工作树</span><span>打开</span></div>
        <div v-for="{path,tree,repo,first} in entries" :key="path" class="ov-row">
          <button :title="path" @click="browse(path)"><Icon name="folder"/><strong class="truncate">{{nameOf(path)}}</strong></button>
          <span v-if="tree?.branch" class="branch-pill" :class="{detached:tree.branch.startsWith('分离')}" @contextmenu.prevent="branchMenu($event,tree)">{{tree.branch}}</span>
          <small v-else>{{tree?.error || '普通目录'}}</small>
          <button class="link-btn" v-if="first" @click="select(first)">{{repo?.count}} 项{{repo?.incomplete?' · 部分':''}}</button>
          <small v-else>{{repo ? '干净' : '—'}}</small>
          <button v-if="repo" @click="treeMenu($event,repo.members)" title="切换工作树"><Icon name="worktree"/>{{repo.members.length}}</button>
          <span v-else>—</span>
          <button class="icon-btn" @click="pathMenu($event,path)"><Icon name="more"/></button>
        </div>
        <p v-if="!entries.length" class="empty">当前没有可显示的变更</p>
      </div>
      <div v-if="includedSources.length" class="org-card">
        <button class="subsumed-toggle" @click="includedOpen = !includedOpen">
          <span class="subsumed-toggle-left"><Icon name="stack"/>已纳入的原生来源 <span class="org-pill is-purple tabular">{{includedSources.length}}</span></span>
          <Icon :name="includedOpen ? 'chevDown' : 'fwd'"/>
        </button>
        <div v-if="includedOpen" class="source-fold-list">
          <div v-for="entry in includedSources" :key="entry.item.id" class="org-row">
            <div class="org-row-left">
              <AgentIcon v-if="entry.item.agents?.[0]" :agent="entry.item.agents[0]" :size="16"/>
              <Icon v-else name="folder"/>
              <div class="dir-text">
                <div class="dir-name">{{workspaceName(entry.item)}}</div>
                <div class="org-row-sub">{{entry.reason}} · {{entry.item.sources.join(' / ')}}</div>
              </div>
            </div>
            <button class="action-btn" @click="promoteIncludedToWorkbench(entry.item.id)">放到工作台</button>
          </div>
        </div>
      </div>
    </div>
  </div>
</template>
