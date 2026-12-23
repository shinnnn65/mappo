<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import type { FeedMessage, RunStatus as Status, Transcript } from './bridge'
import Markdown from './Markdown'
import AgentIdentity from './AgentIdentity.vue'
import RunStatus from './RunStatus.vue'
import { groupFeed } from './feed'

const props = defineProps<{agent:string; content:Transcript; messages:FeedMessage[]; live:boolean; status?:Status}>()
const emit = defineEmits<{width:[number]}>()
const groups = computed(() => groupFeed(props.messages))
const scroll = ref<HTMLElement>()
const failedImages = ref(new Set<string>())
function imageFailed(src: string) {
  failedImages.value.add(src)
}
const preview = ref<HTMLDialogElement>()
const imageSource = ref('')
function enlarge(src: string) {
  imageSource.value = src
  preview.value?.showModal()
}
let atBottom = true
function trackPosition() {
  const area = scroll.value
  if (area) atBottom = area.scrollHeight - area.clientHeight - area.scrollTop < 48
}
function scrollToEnd() {
  if (atBottom && scroll.value) scroll.value.scrollTop = scroll.value.scrollHeight
}
let observer: ResizeObserver
onMounted(() => {
  observer = new ResizeObserver(([entry]) => {
    emit('width',entry.contentRect.width)
    scrollToEnd()
  })
  observer.observe(scroll.value!)
  scrollToEnd()
})
watch(() => props.live, value => { if (value) atBottom = true })
watch(groups,scrollToEnd,{flush:'post'})
onUnmounted(() => observer?.disconnect())
</script>
<template>
  <div ref="scroll" class="chat-scroll view-fade" @scroll.passive="trackPosition">
    <div class="chat-col">
      <small v-if="content.clipped">仅显示最近的会话内容，长消息已截断</small>
      <small v-if="content.limitations">{{content.limitations}}</small>
      <Markdown v-if="content.summary && !messages.length" :text="content.summary"/>
      <small v-if="!content.summary && !messages.length && status!=='running'">暂无可读正文</small>
      <div v-for="(group,index) in groups" :key="group.messages[0].id" :class="group.role==='agent'?'msg-ai':'feed-user-group'">
        <div v-if="group.role==='agent'" class="msg-ai-label">
          <AgentIdentity :agent="agent" :size="16" showName>
            <RunStatus v-if="index===groups.length-1 && status==='running'" status="running" />
          </AgentIdentity>
        </div>
        <div v-for="item in group.messages" :key="item.id" :class="{'msg-user':group.role==='user', commentary:item.phase==='commentary'}">
          <div v-if="item.images?.length" class="chat-images">
            <template v-for="(src,j) in item.images" :key="j">
              <button v-if="src && !failedImages.has(src)" type="button" @click="enlarge(src)" :aria-label="'放大图片 '+(j+1)">
                <img :src="src" :alt="'图片 '+(j+1)" @load="scrollToEnd" @error="imageFailed(src)">
              </button>
              <small v-else>图片 {{j+1}} 不可用</small>
            </template>
          </div>
          <Markdown v-if="item.text" :text="item.text"/>
        </div>
      </div>
      <div v-if="(status==='running' || (live && !status)) && groups.at(-1)?.role!=='agent'" class="msg-ai-label">
        <AgentIdentity :agent="agent" :size="16" showName>
          <RunStatus status="running" />
        </AgentIdentity>
      </div>
    </div>
  </div>
  <dialog ref="preview" class="image-preview" aria-label="图片预览" @close="imageSource=''" @click="preview?.close()">
    <button aria-label="关闭预览" @click="preview?.close()">×</button>
    <img v-if="imageSource" :src="imageSource" alt="会话图片">
  </dialog>
</template>
