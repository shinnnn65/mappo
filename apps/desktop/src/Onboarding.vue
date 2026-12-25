<script setup lang="ts">
import { computed, onBeforeUnmount, reactive, ref, watch } from 'vue'
import AgentIcon from './AgentIcon.vue'
import { ageLabel, itemAgents, onboardingCandidates } from './organizer'
import {
  discovering, finishOnboarding, matchesWorkspace, organized, scanStep, workspaceName
} from './workbench'

const query = ref('')
const selected = reactive(new Set<string>())
const seeded = ref(false)

const base = computed(() => onboardingCandidates(organized.value, 10))
const list = computed(() => {
  const term = query.value.trim().toLowerCase()
  if (!term) return base.value.candidates
  return organized.value.discovered
    .filter(entry => matchesWorkspace(entry.item, term))
    .slice(0, 20)
})

// Seed preselection once when real scan results arrive
watch(
  () => [discovering.value, base.value.preselectedIds.join('\0')] as const,
  ([isScanning]) => {
    if (isScanning || seeded.value || !base.value.candidates.length) return
    seeded.value = true
    for (const id of base.value.preselectedIds) selected.add(id)
  },
  { immediate: true }
)

// Subtle tabular-nums count-up on scan completion
const displayedTotal = ref(organized.value.rawTotal)
const displayedFiltered = ref(organized.value.ignoredDetectedCount)
let rafId = 0

function tweenSummary(fromZero: boolean) {
  const targetTotal = organized.value.rawTotal
  const targetFiltered = organized.value.ignoredDetectedCount
  const reduced = typeof window !== 'undefined' && window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
  if (reduced || typeof requestAnimationFrame !== 'function') {
    displayedTotal.value = targetTotal
    displayedFiltered.value = targetFiltered
    return
  }
  cancelAnimationFrame(rafId)
  const startTotal = fromZero ? 0 : displayedTotal.value
  const startFiltered = fromZero ? 0 : displayedFiltered.value
  const begin = performance.now()
  const duration = fromZero ? 520 : 200
  const tick = (now: number) => {
    const t = Math.min(1, (now - begin) / duration)
    const ease = 1 - Math.pow(1 - t, 3)
    displayedTotal.value = Math.round(startTotal + (targetTotal - startTotal) * ease)
    displayedFiltered.value = Math.round(startFiltered + (targetFiltered - startFiltered) * ease)
    if (t < 1) rafId = requestAnimationFrame(tick)
  }
  rafId = requestAnimationFrame(tick)
}

watch(discovering, (nowScanning, prevScanning) => {
  if (nowScanning) {
    displayedTotal.value = 0
    displayedFiltered.value = 0
    seeded.value = false
    selected.clear()
  } else if (prevScanning) {
    tweenSummary(true)
  }
})

onBeforeUnmount(() => cancelAnimationFrame(rafId))

function toggle(id: string) {
  if (selected.has(id)) selected.delete(id)
  else selected.add(id)
}

function enter() {
  finishOnboarding([...selected])
}

function skip() {
  finishOnboarding([])
}
</script>

<template>
  <section class="main-card onboard-shell" data-tauri-drag-region>
    <div class="onboard-card view-fade">
      <div v-if="discovering" class="onboard-scanning">
        <div class="onboard-scan-head">
          <span class="run-loading"></span>
          <h2>正在扫描本机工作区…</h2>
        </div>
        <div class="scan-steps">
          <div class="scan-step" :class="{'is-active': scanStep <= 1, 'is-done': scanStep > 1}">
            <span class="mono">01</span> 读取本地 Agent
          </div>
          <div class="scan-step" :class="{'is-active': scanStep === 2, 'is-done': scanStep > 2}">
            <span class="mono">02</span> 过滤噪声与失效路径
          </div>
          <div class="scan-step" :class="{'is-active': scanStep >= 3}">
            <span class="mono">03</span> 按最近活跃排序
          </div>
        </div>
      </div>

      <template v-else>
        <header class="onboard-head">
          <h2>挑几个常用项目放入工作台</h2>
          <p class="tabular">
            已扫描 {{ displayedTotal }} 个本地工作区，自动忽略 {{ displayedFiltered }} 个噪声或长期未用项。其余会安静留在「发现」中，随时可搜索。
          </p>
        </header>

        <div class="onboard-search search-box">
          <Icon name="search"/>
          <input v-model="query" type="search" placeholder="搜索其他发现…" aria-label="搜索其他发现">
          <button v-if="query" aria-label="清空搜索" @click="query = ''"><Icon name="xmark"/></button>
        </div>

        <div class="onboard-list" role="list">
          <button v-for="entry in list" :key="entry.item.id" type="button" class="onboard-row"
            :class="{'is-selected': selected.has(entry.item.id)}" role="listitem"
            :aria-pressed="selected.has(entry.item.id)" @click="toggle(entry.item.id)">
            <span class="onboard-check" aria-hidden="true">
              <Icon v-if="selected.has(entry.item.id)" name="check"/>
            </span>
            <Icon :name="entry.item.roots.length > 1 ? 'folderOpen' : 'folder'" class="onboard-folder"/>
            <span class="onboard-name truncate">{{ workspaceName(entry.item) }}</span>
            <span class="onboard-meta tabular">{{ entry.item.roots.length }} 目录</span>
            <span class="agent-row">
              <AgentIcon v-for="agent in itemAgents(entry.item).slice(0, 3)" :key="agent" :agent="agent" :size="15"/>
            </span>
            <span class="onboard-age tabular">{{ ageLabel(entry.latestTs ? new Date(entry.latestTs).toISOString() : entry.item.activity) }}</span>
          </button>
          <p v-if="!list.length" class="empty">没有匹配的发现记录</p>
        </div>

        <footer class="onboard-foot">
          <span class="org-muted tabular">已选 {{ selected.size }} 个</span>
          <div class="onboard-actions">
            <button type="button" class="action-btn" @click="skip">跳过，直接进入</button>
            <button type="button" class="send-btn" @click="enter">
              进入工作台{{ selected.size ? '（' + selected.size + '）' : '' }}
            </button>
          </div>
        </footer>
      </template>
    </div>
  </section>
</template>
