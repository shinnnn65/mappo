<script setup lang="ts">
import { computed } from 'vue'
import { label } from './workbench'
import AgentIcon from './AgentIcon.vue'

const props = withDefaults(defineProps<{ agent: string; size?: number; showName?: boolean }>(), {
  size: 16,
  showName: false
})
const name = computed(() => label(props.agent, false))
</script>
<template>
  <span class="agent-identity" :class="{'is-header':showName}" :title="showName ? undefined : name" :aria-label="showName ? undefined : name">
    <AgentIcon :agent="agent" :size="size" />
    <span v-if="showName" class="agent-name">{{name}}</span>
    <slot />
  </span>
</template>
