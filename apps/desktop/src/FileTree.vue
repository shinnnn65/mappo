<script setup lang="ts">
import { nextTick, reactive, watch } from 'vue'
import { request, type Entry } from './bridge'
import { current, revision, where, browse } from './workbench'
import { pathMenu } from './menu'
import { usePreview } from './usePreview'
import FileIcon from './FileIcon.vue'
const props = defineProps<{path:string; depth:number}>()
const expanded = reactive(new Set<string>())
const { content, message, load } = usePreview<Entry[]>()
const relative = (name:string) => props.path ? props.path+'/'+name : name
const root = where.root
const id = current.value!.id
watch(revision, () => load(() => request('list',id,{root,path:props.path}), true), {immediate:true})
watch([content, () => where.path], async () => {
  if (!content.value) return
  for (const item of content.value) {
    const path = relative(item.name)
    if (item.directory && where.path.startsWith(path+'/')) expanded.add(item.name)
    if (where.path===path) {
      await nextTick()
      document.querySelector('.file-tree.is-active')?.scrollIntoView({block:'nearest'})
    }
  }
})
function pick(item:Entry) {
  if (!item.directory) return browse(root,relative(item.name))
  if (expanded.has(item.name)) expanded.delete(item.name)
  else expanded.add(item.name)
}
</script>
<template>
  <div class="folder" :class="{'tree-guides': depth > 0}" :style="{'--guide-x': (depth*14+1)+'px'}">
    <small class="tree-head" v-if="!content?.length">{{message || '空目录'}}</small>
    <template v-for="item in content" :key="item.name">
      <button class="file-row file-tree" :title="relative(item.name)" :style="{paddingLeft:(depth*14+8)+'px'}"
        :class="{'is-active':where.path===relative(item.name)}" @click="pick(item)"
        @contextmenu.prevent="!item.directory && pathMenu($event,root,relative(item.name))">
        <Icon v-if="item.directory" :name="expanded.has(item.name)?'chevDown':'fwd'"/>
        <FileIcon :name="item.name" :directory="item.directory" :expanded="expanded.has(item.name)"/><span class="truncate">{{item.name}}</span>
      </button>
      <FileTree v-if="item.directory && expanded.has(item.name)" :path="relative(item.name)" :depth="depth+1"/>
    </template>
  </div>
</template>
