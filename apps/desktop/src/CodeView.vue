<script setup lang="ts">
import { computed, ref, onMounted, onUnmounted } from 'vue'
import { codeLines } from './codeLines'
import { positions } from './workbench'
const props = defineProps<{ text:string; diff:boolean; untracked:boolean; identity:string }>()
const emit = defineEmits<{stats:[number[]]}>()
const viewport = ref<HTMLElement>()
const offset = ref(positions.get(props.identity) || 0)
const height = ref(800)
const { lines, added, removed } = codeLines(props.text, props.diff, props.untracked)
const start = computed(() => Math.max(0, Math.floor(offset.value / 22) - 10))
const visible = computed(() => lines.slice(start.value,start.value+Math.ceil(height.value/22)+20))
const observer = new ResizeObserver(([entry]) => height.value=entry.contentRect.height)
onMounted(() => {
  emit('stats',[added,removed])
  observer.observe(viewport.value!)
  viewport.value!.scrollTop = offset.value
  offset.value = viewport.value!.scrollTop
})
function scroll() {
  offset.value = viewport.value!.scrollTop
  positions.set(props.identity,offset.value)
}
onUnmounted(() => observer.disconnect())
function tokenClass(part:string) {
  if (/^(#|\/\/)/.test(part)) return 'comment'
  return /^['"]/.test(part) ? 'literal' : 'keyword'
}
function highlight(text:string) {
  return text.split(/(\/\/.*|#.*|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|\b(?:true|false|null|let|const|var|func|return|if|else|import|class|def|fn|pub|struct|async|await|export|function|type|interface|from|for|in|while|match|\d+)\b)/g)
}
</script>
<template>
  <div ref="viewport" class="code-scroll" @scroll="scroll">
    <div :style="{height:lines.length*22+'px',paddingTop:start*22+'px'}">
      <div v-for="(line,i) in visible" :key="start+i" class="code-line" :class="line.kind">
        <span v-if="diff" class="ln">{{line.old}}</span><span class="ln">{{line.num}}</span>
        <span v-if="diff" class="sg">{{line.sign}}</span>
        <span v-if="line.kind==='is-hunk' || line.text.length>4096">{{line.text}}</span>
        <span v-else><span v-for="(part,j) in highlight(line.text)" :key="j"
          :class="j%2 ? tokenClass(part) : ''">{{part}}</span></span>
      </div>
    </div>
  </div>
</template>
