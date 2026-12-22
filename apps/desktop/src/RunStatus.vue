<script setup lang="ts">
import type { RunStatus } from './bridge'
import { runLabels } from './workbench'

defineProps<{ status?: RunStatus }>()
</script>
<template>
  <span v-if="status==='running'" class="run-loading" role="status" :aria-label="runLabels.running" :title="runLabels.running"></span>
  <span v-else-if="status" class="run-label" :data-status="status">{{runLabels[status]}}</span>
</template>
