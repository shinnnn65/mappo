<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import IconButton from './IconButton.vue'

const props = defineProps<{
  width?:number; name:string; sendable:boolean
  busyElsewhere:boolean; live:boolean; blocked:boolean; approval?:[string,string]
}>()
const emit = defineEmits<{
  send: []; stop: []; approve: [string,boolean]; openDraft: []
}>()
const draft = defineModel<string>({required:true})
const input = ref<HTMLTextAreaElement>()
const disabled = computed(() => !draft.value.trim() || props.blocked || props.live || !props.sendable)
const submitLabel = computed(() => props.busyElsewhere ? '重试' : '发送')
function send() {
  if (!disabled.value) emit('send')
}
function keydown(event: KeyboardEvent) {
  if (event.key !== 'Enter' || event.isComposing || !(event.metaKey || event.ctrlKey)) return
  event.preventDefault()
  if (!event.repeat) send()
}
function resize() {
  const box = input.value
  if (!box) return
  box.style.height = 'auto'
  box.style.height = box.scrollHeight + 'px'
}
watch([draft, input, () => props.width],resize,{flush:'post'})
</script>
<template>
  <div class="draft-wrap" :style="{width:width?width+'px':'100%'}">
    <div class="draft-col">
      <template v-if="sendable">
        <div v-if="live && approval" class="turn-approval">
          <strong>{{name}} 请求授权</strong>
          <pre>{{approval[1] || '缺少操作详情，请拒绝并在原应用中确认'}}</pre>
          <div class="flex">
            <button class="action-btn" @click="emit('approve',approval[0],false)">拒绝</button>
            <button class="action-btn" :disabled="!approval[1]" @click="emit('approve',approval[0],true)">允许一次</button>
          </div>
        </div>
        <div v-if="busyElsewhere && !live" class="turn-busy" role="status">
          <span>原会话被占用，释放后可重试。</span>
          <IconButton icon="external" label="复制并打开原会话" :disabled="!draft.trim()" @click="emit('openDraft')"/>
        </div>
        <form class="draft-box" @submit.prevent="send">
          <textarea ref="input" v-model="draft" rows="1" :placeholder="'发送到当前 '+name+' 会话…'"
            aria-label="消息" @keydown="keydown"></textarea>
          <IconButton v-if="live" icon="stop" label="停止" @click="emit('stop')"/>
          <IconButton v-else type="submit" :icon="busyElsewhere?'refresh':'send'" :label="submitLabel"
            :hint="submitLabel+'（⌘ / Ctrl + Enter）'" :disabled="disabled"/>
        </form>
      </template>
    </div>
  </div>
</template>
