<script setup lang="ts">
import { nextTick, onUnmounted, shallowRef } from 'vue'
import { perform, type Action } from './menu'

defineProps<{ actions: Action[] }>()
const expanded = shallowRef<Action>()

let closeTimer = 0
function close() {
  clearTimeout(closeTimer)
  expanded.value = undefined
}
function expand(action: Action) {
  clearTimeout(closeTimer)
  if ('submenu' in action) expanded.value = action
  // Allow diagonal pointer movement over a neighboring row into the submenu.
  else if (expanded.value) closeTimer = window.setTimeout(close, 220)
}
onUnmounted(() => clearTimeout(closeTimer))
async function openWithKeyboard(event: KeyboardEvent, action: Action) {
  if (!('submenu' in action)) return
  const trigger = event.currentTarget as HTMLButtonElement
  expand(action)
  await nextTick()
  trigger.nextElementSibling?.querySelector('button')?.focus()
}
function collapse(event: KeyboardEvent) {
  if (!expanded.value) return
  const trigger = (event.currentTarget as HTMLElement).querySelector<HTMLButtonElement>('button[aria-expanded="true"]')
  close()
  trigger?.focus()
  event.stopPropagation()
}
</script>

<template>
  <div class="popup" :class="{'has-submenu':actions.some(a => 'submenu' in a)}"
    @pointerleave="close" @keydown.left="collapse" @keydown.esc="collapse">
    <template v-for="(action,index) in actions" :key="action.title+action.hint+index">
      <div v-if="action.separator" class="popup-separator" role="separator"></div>
      <div v-else class="popup-entry" @pointerenter="expand(action)">
        <button :class="{'popup-row':action.icon || action.checked!==undefined, 'is-checked':action.checked}"
          :aria-expanded="'submenu' in action ? expanded===action : undefined"
          :aria-pressed="action.checked"
          @click="'run' in action ? perform(action.run) : expand(action)"
          @keydown.right.prevent="openWithKeyboard($event,action)">
          <Icon v-if="action.icon" :name="action.icon" class="popup-icon"/>
          <span class="truncate">{{action.title}}</span>
          <Icon v-if="'submenu' in action" name="fwd" class="popup-icon"/>
          <Icon v-if="action.checked" name="check" class="popup-check"/>
          <small v-if="action.hint" :title="action.hint">{{action.hint}}</small>
        </button>
        <PopupMenu v-if="'submenu' in action && expanded===action" :actions="action.submenu"/>
      </div>
    </template>
  </div>
</template>
