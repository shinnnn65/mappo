<script setup lang="ts">
import { computed } from 'vue'
import { appTheme } from './workbench'
import { resolveFileIcon } from './fileIcons'

const props = withDefaults(defineProps<{
  name: string
  directory?: boolean
  expanded?: boolean
}>(), { directory: false, expanded: false })

const icon = computed(() => resolveFileIcon(props.name, {
  directory: props.directory,
  expanded: props.expanded,
  light: appTheme.value === 'light'
}))
</script>
<template>
  <img class="file-icon" :src="'./file-icons/' + icon" :data-icon="icon" alt="" aria-hidden="true" draggable="false">
</template>
