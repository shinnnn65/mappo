<script setup lang="ts">
import { ref, watch, nextTick } from 'vue'
import { menu } from './menu'
import { settings } from './workbench'

defineProps<{ label: string; active: boolean }>()
defineEmits<{ clear: [] }>()
const trigger = ref<HTMLButtonElement>()
const panel = ref<HTMLElement>()
const open = ref(false)
const position = ref({ left: '', top: '' })

function toggle() {
  menu.value = undefined
  if (!open.value) {
    const rect = trigger.value!.getBoundingClientRect()
    position.value = { left: Math.max(10, rect.right - 254) + 'px', top: rect.bottom + 6 + 'px' }
  }
  open.value = !open.value
}
function outside(event: Event) {
  const target = event.target as Node
  if (!panel.value?.contains(target) && !trigger.value?.contains(target)) close()
}
function close() {
  open.value = false
}
function escape(event: KeyboardEvent) {
  if (event.key !== 'Escape' || event.isComposing) return
  event.stopPropagation()
  close()
  trigger.value?.focus()
}
watch(settings, close)
watch(open, (visible, _, cleanup) => {
  if (!visible) return
  document.addEventListener('pointerdown', outside, true)
  document.addEventListener('focusin', outside)
  document.addEventListener('keydown', escape, true)
  window.addEventListener('resize', close)
  nextTick(() => panel.value?.focus())
  cleanup(() => {
    document.removeEventListener('pointerdown', outside, true)
    document.removeEventListener('focusin', outside)
    document.removeEventListener('keydown', escape, true)
    window.removeEventListener('resize', close)
  })
})
</script>

<template>
  <button ref="trigger" class="icon-btn" :class="{'is-active':open || active}" aria-haspopup="dialog"
    :aria-expanded="open" :aria-label="label" :title="label" @click="toggle"><Icon name="filter"/></button>
  <div v-if="open" ref="panel" class="filter-popover" role="dialog" :aria-label="label" tabindex="-1" :style="position">
    <header><strong>{{label}}</strong><button class="link-btn" :disabled="!active" @click="$emit('clear')">清除筛选</button></header>
    <slot/>
  </div>
</template>
