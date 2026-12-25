<script setup lang="ts">
defineProps<{ name: string }>()
</script>
<template>
  <svg v-if="name === 'search'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><circle cx="9" cy="9" r="5.5"/><path d="m13.2 13.2 3.3 3.3"/></svg>
  <svg v-else-if="name === 'plus'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="M10 4.5v11M4.5 10h11"/></svg>
  <svg v-else-if="name === 'refresh'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><path d="M16.2 10a6.2 6.2 0 1 1-1.8-4.4"/><path d="M16.2 3.8v3.4h-3.4"/></svg>
  <svg v-else-if="name === 'folder'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="M2.8 6.4A1.7 1.7 0 0 1 4.5 4.7h3.1l1.5 1.7h6.4a1.7 1.7 0 0 1 1.7 1.7v6a1.7 1.7 0 0 1-1.7 1.7H4.5a1.7 1.7 0 0 1-1.7-1.7z"/></svg>
  <svg v-else-if="name === 'folderOpen'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="M2.8 14.8V6.2A1.5 1.5 0 0 1 4.3 4.7h3.2l1.4 1.6h6.1a1.5 1.5 0 0 1 1.5 1.5v1.1"/><path d="M2.8 15.1 4.5 9.8a1.2 1.2 0 0 1 1.15-.85h11.1a1 1 0 0 1 .95 1.3l-1.55 4.85a1.2 1.2 0 0 1-1.15.85H3.95a1.2 1.2 0 0 1-1.15-.85z"/></svg>
  <svg v-else-if="name === 'stack'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="m10 3.5 6.8 3.6L10 10.7 3.2 7.1z"/><path d="m3.2 10.4 6.8 3.6 6.8-3.6M3.2 13.6l6.8 3.6 6.8-3.6"/></svg>
  <svg v-else-if="name === 'gear'" aria-hidden="true" viewBox="0 0 20 20" width="15" height="15"><circle cx="10" cy="10" r="2.3"/><path d="M10 2.6L11.44 2.74L12.03 5.1L12.94 5.59L15.23 4.77L16.15 5.89L14.9 7.97L15.2 8.97L17.4 10L17.26 11.44L14.9 12.03L14.41 12.94L15.23 15.23L14.11 16.15L12.03 14.9L11.03 15.2L10 17.4L8.56 17.26L7.97 14.9L7.06 14.41L4.77 15.23L3.85 14.11L5.1 12.03L4.8 11.03L2.6 10L2.74 8.56L5.1 7.97L5.59 7.06L4.77 4.77L5.89 3.85L7.97 5.1L8.97 4.8Z"/></svg>
  <svg v-else-if="name === 'back'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="m12 4.8-5.2 5.2L12 15.2"/></svg>
  <svg v-else-if="name === 'fwd'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="m8 4.8 5.2 5.2L8 15.2"/></svg>
  <svg v-else-if="name === 'arrowLeft'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="M15.5 10H4.8M9.2 5.5 4.8 10l4.4 4.5"/></svg>
  <svg v-else-if="name === 'branch'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><circle cx="5.5" cy="4.5" r="2"/><circle cx="5.5" cy="15.5" r="2"/><circle cx="14.5" cy="7.5" r="2"/><path d="M5.5 6.5v7M14.5 9.5c0 2.6-2.8 3.2-9 3.2"/></svg>
  <svg v-else-if="name === 'worktree'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><circle cx="5.5" cy="4.5" r="1.9"/><circle cx="14.5" cy="4.5" r="1.9"/><circle cx="10" cy="15.5" r="1.9"/><path d="M5.5 6.4v1.8a3.2 3.2 0 0 0 3.2 3.2h2.6a3.2 3.2 0 0 0 3.2-3.2V6.4M10 11.4v2.2"/></svg>
  <svg v-else-if="name === 'chat'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><path d="M3 5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v6.5a2 2 0 0 1-2 2H8.5L4 17v-3.5H5a2 2 0 0 1-2-2z"/></svg>
  <svg v-else-if="name === 'grid'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><rect x="3" y="3" width="6" height="6" rx="1.5"/><rect x="11" y="3" width="6" height="6" rx="1.5"/><rect x="3" y="11" width="6" height="6" rx="1.5"/><rect x="11" y="11" width="6" height="6" rx="1.5"/></svg>
  <svg v-else-if="name === 'doc'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><path d="M5.5 2.8h6l3.5 3.5v10.9a1.2 1.2 0 0 1-1.2 1.2H5.5a1.2 1.2 0 0 1-1.2-1.2V4a1.2 1.2 0 0 1 1.2-1.2z"/><path d="M11.5 2.8V6.5h3.5"/></svg>
  <svg v-else-if="name === 'more'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><circle cx="4.5" cy="10" r="1.2" fill="currentColor" stroke="none"/><circle cx="10" cy="10" r="1.2" fill="currentColor" stroke="none"/><circle cx="15.5" cy="10" r="1.2" fill="currentColor" stroke="none"/></svg>
  <svg v-else-if="name === 'copy'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><rect x="7" y="7" width="9.5" height="9.5" rx="2"/><path d="M4.8 13H4.5a1.5 1.5 0 0 1-1.5-1.5v-7A1.5 1.5 0 0 1 4.5 3h7A1.5 1.5 0 0 1 13 4.5v.3"/></svg>
  <svg v-else-if="name === 'check'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><path d="m4.5 10.5 3.5 3.5 7.5-8"/></svg>
  <svg v-else-if="name === 'trash'" aria-hidden="true" viewBox="0 0 16 16" width="12.5" height="12.5"><path d="M3 4.5h10M6.2 4.5V3.2h3.6v1.3M5 4.5l.6 8.3h4.8l.6-8.3"/></svg>
  <svg v-else-if="name === 'filter'" aria-hidden="true" viewBox="0 0 16 16" width="14" height="14"><path d="M2.5 4h11M4.5 8h7M6.5 12h3"/></svg>
  <svg v-else-if="name === 'compose'" aria-hidden="true" viewBox="0 0 16 16" width="13.5" height="13.5"><path d="M9.5 3.2 12.8 6.5M3 13l.8-3.3L10.8 2.7l2.5 2.5-7 7z"/></svg>
  <svg v-else-if="name === 'up'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><path d="m5 12 5-5 5 5"/></svg>
  <svg v-else-if="name === 'chevDown'" aria-hidden="true" viewBox="0 0 16 16" width="12" height="12"><path d="m4 6 4 4 4-4"/></svg>
  <svg v-else-if="name === 'collapseAll'" aria-hidden="true" viewBox="0 0 20 20" width="14" height="14"><path d="m6.5 4.5 3.5 3.5 3.5-3.5"/><path d="m6.5 15.5 3.5-3.5 3.5 3.5"/></svg>
  <svg v-else-if="name === 'expandAll'" aria-hidden="true" viewBox="0 0 20 20" width="14" height="14"><path d="m6.5 8 3.5-3.5L13.5 8"/><path d="m6.5 12 3.5 3.5 3.5-3.5"/></svg>
  <svg v-else-if="name === 'sun'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><circle cx="10" cy="10" r="3.2"/><path d="M10 2.8v1.6M10 15.6v1.6M2.8 10h1.6M15.6 10h1.6M4.9 4.9l1.1 1.1M14 14l1.1 1.1M15.1 4.9 14 6M6 14l-1.1 1.1"/></svg>
  <svg v-else-if="name === 'shield'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="M10 2.8 16 5.2v4.6c0 3.7-2.5 6.4-6 7.5-3.5-1.1-6-3.8-6-7.5V5.2z"/></svg>
  <svg v-else-if="name === 'info'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><circle cx="10" cy="10" r="7"/><path d="M10 9v4.2"/><circle cx="10" cy="6.6" r="0.8" fill="currentColor" stroke="none"/></svg>
  <svg v-else-if="name === 'sliders'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="M3.5 6h9M15.5 6h1M3.5 10h3M9.5 10h7M3.5 14h10M16.5 14h0"/><circle cx="14" cy="6" r="1.5"/><circle cx="8" cy="10" r="1.5"/><circle cx="15" cy="14" r="1.5"/></svg>
  <svg v-else-if="name === 'sort'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><path d="M7 15.5v-11M4.5 7 7 4.5 9.5 7"/><path d="M13 4.5v11M10.5 13 13 15.5l2.5-2.5"/></svg>
  <svg v-else-if="name === 'clock'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><circle cx="10" cy="10" r="6.5"/><path d="M10 6.2V10l2.6 1.6"/></svg>
  <svg v-else-if="name === 'grip'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><circle cx="7.5" cy="5.5" r="1.1" fill="currentColor" stroke="none"/><circle cx="12.5" cy="5.5" r="1.1" fill="currentColor" stroke="none"/><circle cx="7.5" cy="10" r="1.1" fill="currentColor" stroke="none"/><circle cx="12.5" cy="10" r="1.1" fill="currentColor" stroke="none"/><circle cx="7.5" cy="14.5" r="1.1" fill="currentColor" stroke="none"/><circle cx="12.5" cy="14.5" r="1.1" fill="currentColor" stroke="none"/></svg>
  <svg v-else-if="name === 'xmark'" aria-hidden="true" viewBox="0 0 12 12" width="10" height="10"><path d="m3 3 6 6M9 3 3 9"/></svg>
  <svg v-else-if="name === 'list'" aria-hidden="true" viewBox="0 0 20 20" width="14" height="14"><path d="M7 5h9M7 10h9M7 15h9M4 5h.01M4 10h.01M4 15h.01"/></svg>
  <svg v-else-if="name === 'tree'" aria-hidden="true" viewBox="0 0 20 20" width="14" height="14"><path d="M4 4v12M4 7h4M4 12h4"/><rect x="9" y="4.5" width="7" height="5" rx="1"/><rect x="9" y="10.5" width="7" height="5" rx="1"/></svg>
  <svg v-else-if="name === 'send'" aria-hidden="true" viewBox="0 0 20 20" width="18" height="18"><path stroke-width="2.1" d="M10 16V4m-5.5 5.5L10 4l5.5 5.5"/></svg>
  <svg v-else-if="name === 'stop'" aria-hidden="true" viewBox="0 0 20 20" width="18" height="18"><rect x="4" y="4" width="12" height="12" rx="2.2" fill="currentColor" stroke="none"/></svg>
  <svg v-else-if="name === 'external'" aria-hidden="true" viewBox="0 0 20 20" width="16" height="16"><path d="M11 3h6v6M17 3l-8 8M8 4H5a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h9a2 2 0 0 0 2-2v-3"/></svg>
  <svg v-else-if="name === 'source'" aria-hidden="true" viewBox="0 0 20 20" width="16" height="16"><path d="M6 6l-4 4 4 4m8-8 4 4-4 4M12 3 8 17"/></svg>
  <svg v-else-if="name === 'preview'" aria-hidden="true" viewBox="0 0 20 20" width="16" height="16"><path d="M1.5 10Q10-2 18.5 10 10 22 1.5 10Z"/><circle cx="10" cy="10" r="2.6"/></svg>
  <svg v-else-if="name === 'diff'" aria-hidden="true" viewBox="0 0 20 20" width="16" height="16"><rect x="1.5" y="3" width="17" height="14" rx="2"/><path d="M10 3v14M4 10h3.5m5 0H16m-1.75-1.75v3.5"/></svg>
  <svg v-else-if="name === 'reset'" aria-hidden="true" viewBox="0 0 20 20" width="16" height="16"><path d="M4 8a6.5 6.5 0 1 1 .7 6M3.5 3.5V8H8"/></svg>
  <svg v-else-if="name === 'inbox'" aria-hidden="true" viewBox="0 0 20 20" width="14.5" height="14.5"><path d="M3 11.8V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v6.8l-1.3 3.7a1.2 1.2 0 0 1-1.15.85H5.45a1.2 1.2 0 0 1-1.15-.85z"/><path d="M3 11.8h3.8l1.2 1.8h4l1.2-1.8H17"/></svg>
  <svg v-else-if="name === 'merge'" aria-hidden="true" viewBox="0 0 20 20" width="14" height="14"><circle cx="5" cy="4.5" r="1.9"/><circle cx="15" cy="4.5" r="1.9"/><circle cx="10" cy="15.5" r="1.9"/><path d="M5 6.4v1.8c0 2.8 5 3.1 5 5.4M15 6.4v1.8c0 2.8-5 3.1-5 5.4"/></svg>
  <svg v-else-if="name === 'sparkles'" aria-hidden="true" viewBox="0 0 20 20" width="13.5" height="13.5"><path d="m10 2.2 1.9 5 5 1.9-5 1.9-1.9 5-1.9-5-5-1.9 5-1.9z"/></svg>
  <svg v-else-if="name === 'archive'" aria-hidden="true" viewBox="0 0 20 20" width="14" height="14"><rect x="2.5" y="3.2" width="15" height="3.8" rx="1.2"/><path d="M4 7v8.5A1.5 1.5 0 0 0 5.5 17h9a1.5 1.5 0 0 0 1.5-1.5V7"/><path d="M8 11h4"/></svg>
</template>
