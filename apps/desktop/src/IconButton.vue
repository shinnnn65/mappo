<script setup lang="ts">
defineProps<{ icon: string; label: string; hint?: string; type?: 'button' | 'submit' }>()
</script>
<template>
  <button class="icon-btn" :type="type || 'button'" :aria-label="label" :title="hint || label">
    <Icon :name="icon" />
  </button>
</template>
