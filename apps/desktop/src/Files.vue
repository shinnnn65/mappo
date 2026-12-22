<script setup lang="ts">
import { computed } from 'vue'
import { nameOf } from './bridge'
import { roots, where, treeAt, browse, repos } from './workbench'
import { branchMenu, treeMenu, pathMenu } from './menu'
import FileTree from './FileTree.vue'
const tree = computed(() => treeAt(where.root))
const repo = computed(() => repos.value.find(r => r.id===tree.value?.repo))
</script>
<template>
  <div class="mid-head">
    <select class="grow" :value="where.root" :title="where.root" aria-label="工作区目录" @change="browse(($event.target as HTMLSelectElement).value)">
      <option v-for="root in roots" :key="root" :value="root">{{nameOf(root)}} · {{root}}</option>
    </select>
    <button class="icon-btn" title="目录操作" @click="pathMenu($event,where.root)"><Icon name="more"/></button>
  </div>
  <div class="flex tree-head" v-if="tree?.branch && repo">
    <span class="branch-pill" :class="{linked:tree.linked,detached:tree.branch.startsWith('分离')}" @contextmenu.prevent="branchMenu($event,tree)">{{tree.branch}}</span>
    <button class="push" @click="treeMenu($event,repo.members)"><Icon name="stack"/>{{repo.members.length}}</button>
  </div>
  <div class="mid-body"><FileTree :key="where.root" path="" :depth="0"/></div>
</template>
