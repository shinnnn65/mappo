<script setup lang="ts">
import { treeIndent, type TreeNode } from './changeTree'
import { folded, rows, select, selected, toggleChange } from './workbench'
import FileIcon from './FileIcon.vue'

defineProps<{ nodes: TreeNode[]; scope: string; depth?: number }>()

function rowFor(choices: Extract<TreeNode, {type: 'file'}>['rows']) {
  return choices.find(row => rows.value[selected.value] === row) || choices[0]
}
function key(node: TreeNode, scope: string) {
  return scope + ':' + node.path
}
</script>
<template>
  <div class="change-nodes" :class="{'tree-guides': (depth||0) > 0}" :style="{'--guide-x': ((depth||0)*10+16)+'px'}">
    <template v-for="(node, index) in nodes" :key="node.type + ':' + node.path + ':' + index">
      <button v-if="node.type==='folder'" class="tree-folder" :style="{paddingLeft:treeIndent(depth||0)}"
        :title="node.path" @click="toggleChange(key(node,scope))">
        <Icon :name="folded.has(key(node,scope))?'fwd':'chevDown'" class="tree-chev"/>
        <FileIcon :name="node.name" directory :expanded="!folded.has(key(node,scope))"/>
        <span class="truncate">{{node.name}}</span>
      </button>
      <ChangeNodes v-if="node.type==='folder' && !folded.has(key(node,scope))"
        :nodes="node.children" :scope="scope" :depth="(depth||0)+1"/>
      <button v-else-if="node.type==='file'" class="file-row change" :style="{paddingLeft:treeIndent(depth||0,12)}"
        :class="{'is-active':node.rows.includes(rows[selected])}" :title="node.rows[0].change.path" @click="select(rowFor(node.rows))">
        <FileIcon :name="node.name"/>
        <span class="truncate">{{node.name}}</span>
        <span class="flag" :class="{'is-add':['A','?'].includes(node.rows[0].change.status),danger:node.rows[0].change.status==='D'}">{{node.rows[0].change.status}}</span>
        <small v-if="node.rows.length>1" class="tree-duplicate">{{node.rows.length}}</small>
      </button>
    </template>
  </div>
</template>
