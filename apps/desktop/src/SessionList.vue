<script setup lang="ts">
import IconButton from './IconButton.vue'
import { ref, watch } from 'vue'
import { nameOf, type Session } from './bridge'
import { agents, label, roots, rootLabel, where, go, runs, runKey } from './workbench'
import FilterPopover from './FilterPopover.vue'
import AgentIdentity from './AgentIdentity.vue'
import RunStatus from './RunStatus.vue'

const props = defineProps<{filtered: Session[]; selected?: string; following: boolean; error: string}>()
const emit = defineEmits<{compose: []; reload: []}>()
const query = defineModel<string>('query', {required:true})
const agent = defineModel<string>('agent', {required:true})
const limit = ref(100)
watch(() => props.filtered, items => {
  limit.value = Math.max(100,items.findIndex(s=>s.id===props.selected)+1)
}, {immediate:true})
const statusOf = (item:Session) => runs.get(runKey(item))?.status
const clock = new Intl.DateTimeFormat(undefined,{hour:'2-digit',minute:'2-digit',hour12:false})
function shortDate(updated:string) {
  const date = new Date(updated)
  const today = new Date()
  if (date.toDateString() === today.toDateString()) return clock.format(date)
  if (date.getFullYear() === today.getFullYear()) return updated.slice(5,10)
  return updated.slice(0, 10)
}
</script>
<template>
  <div class="mid-pane">
    <div class="filter-row icon-bar">
      <div class="search-box"><Icon name="search"/><input type="search" placeholder="搜索会话" v-model="query"></div>
      <FilterPopover label="筛选会话" :active="!!(agent || where.filter)" @clear="agent='';go({filter:''})">
        <div role="group" aria-label="筛选应用">
          <small>应用</small>
          <div class="filter-agents">
            <button class="agent-filter-btn" :aria-pressed="!agent" title="全部应用" @click="agent=''">全部</button>
            <button v-for="a in agents" :key="a" class="agent-filter-btn"
              :aria-pressed="agent===a" :aria-label="label(a,false)" :title="label(a,false)" @click="agent=agent===a?'':a">
              <AgentIdentity :agent="a" :size="18" />
            </button>
          </div>
        </div>
        <label><small>目录或工作树</small>
          <select class="filter-select" :value="where.filter" :title="where.filter || '全部目录'" aria-label="筛选目录" @change="go({filter:($event.target as HTMLSelectElement).value})">
            <option value="">全部目录</option>
            <option v-for="r in roots" :key="r" :value="r" :title="r">{{rootLabel(r)}}</option>
          </select>
        </label>
      </FilterPopover>
      <button class="icon-btn" aria-label="新会话" title="新会话" @click="emit('compose')"><Icon name="compose"/></button>
    </div>
    <div v-if="agent || where.filter" class="active-chips">
      <button class="chip" v-if="agent" :title="'移除 '+label(agent,false)+' 筛选'" @click="agent=''"><AgentIdentity :agent="agent" :size="13" />{{label(agent,false)}}<Icon name="xmark"/></button>
      <button class="chip" v-if="where.filter" :title="where.filter" @click="go({filter:''})">{{rootLabel(where.filter)}}<Icon name="xmark"/></button>
    </div>
    <div class="mid-body">
      <button v-for="item in filtered.slice(0,limit)" :key="item.id" class="session-item"
        :title="`${label(item.agent,false)} · ${item.updated.slice(0,10)}\n${item.title || '无标题'}`"
        :aria-current="selected===item.id" :class="{'is-active':selected===item.id}" @click="go({session:item.id})">
        <span class="session-top">
          <AgentIdentity :agent="item.agent" :size="15" />
          <span class="session-title">{{item.title || '无标题'}}</span>
          <RunStatus :status="statusOf(item)" />
          <span v-if="!statusOf(item)" class="session-time">{{shortDate(item.updated)}}</span>
        </span>
        <small class="session-sub truncate">{{item.roots.map(nameOf).join(' · ')}}</small>
      </button>
      <IconButton v-if="filtered.length>limit" class="load-more" icon="chevDown" label="加载更多" @click="limit+=100"/>
      <div v-if="!filtered.length" class="empty">{{error || '没有匹配的会话'}}</div>
    </div>
    <div class="mid-footer">{{filtered.length}} 条会话<IconButton v-if="error" icon="refresh" label="重新读取" @click="emit('reload')"/><span v-else-if="following">跟随更新</span></div>
  </div>
</template>
