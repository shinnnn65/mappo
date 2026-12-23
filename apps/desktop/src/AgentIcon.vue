<script setup lang="ts">
import { computed } from 'vue'
import cursorIcon from '../../web/icons/cursor.png'
import codexIcon from '../../web/icons/codex.png'
import antigravityIcon from '../../web/icons/antigravity.svg'
import dshIcon from '../../web/icons/dsh.png'

const props = withDefaults(defineProps<{ agent: string; size?: number }>(), {
  size: 16
})

const icons: Record<string, { src: string; padded?: boolean }> = {
  cursor: { src: cursorIcon },
  codex: { src: codexIcon },
  antigravity: { src: antigravityIcon, padded: true },
  dsh: { src: dshIcon }
}

const entry = computed(() => icons[props.agent])
const style = computed(() => ({
  width: props.size + 'px',
  height: props.size + 'px',
  borderRadius: Math.max(4, Math.round(props.size * 0.27)) + 'px'
}))
</script>
<template>
  <span
    v-if="entry"
    class="agent-icon"
    :class="['is-' + agent, { 'is-padded': entry.padded }]"
    :style="style"
    aria-hidden="true"
  >
    <img :src="entry.src" alt="" draggable="false" />
  </span>
  <span v-else class="ag-glyph" :style="style" aria-hidden="true">{{ (agent[0] || '?').toUpperCase() }}</span>
</template>
