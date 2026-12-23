<script setup lang="ts">
import IconButton from './IconButton.vue'
import { ref } from 'vue'
import { workspaceName, current, rows, busy, refresh, previous, next, move, tabs, icons, tab, where, agents, label, incomplete, statusError, sessionRunCount } from './workbench'
import { openAgent, workspaceMenu } from './menu'
import Changes from './Changes.vue'
import Files from './Files.vue'
import Sessions from './Sessions.vue'
import Overview from './Overview.vue'
import Preview from './Preview.vue'
import AgentIcon from './AgentIcon.vue'
const width = ref(312)
function resize(event: PointerEvent) {
  const grip = event.target as HTMLElement
  grip.setPointerCapture(event.pointerId)
  const start = width.value
  grip.onpointermove = e => width.value = Math.max(260,Math.min(460,innerWidth-602,start+e.clientX-event.clientX))
  grip.onlostpointercapture = () => grip.onpointermove = null
}
</script>

<template>
  <header class="topbar" data-tauri-drag-region>
    <div class="topbar-left" data-tauri-drag-region>
      <div class="nav-arrows icon-bar">
        <button class="icon-btn" data-tip="后退" :disabled="!previous.length" @click="move(false)"><Icon name="back"/></button>
        <button class="icon-btn" data-tip="前进" :disabled="!next.length" @click="move(true)"><Icon name="fwd"/></button>
      </div>
      <span class="ws-title" :title="workspaceName(current)" data-tauri-drag-region>{{workspaceName(current)}}</span>
      <nav class="view-seg" aria-label="主视图切换">
        <div class="thumb" :style="{width:'34px',transform:'translateX('+(tabs.indexOf(where.tab)*36+3)+'px)'}"></div>
        <button v-for="(name,i) in tabs" :key="name" :data-tip="name+' ⌘'+(i+1)" :aria-label="name"
          :class="{'is-active':where.tab===name}" @click="tab(name)">
          <Icon :name="icons[i]"/>
          <span v-if="i===0 && rows.length" class="tab-badge">{{rows.length}}{{incomplete?'+':''}}</span>
          <span v-else-if="i===1 && sessionRunCount" class="tab-badge" :aria-label="sessionRunCount+' 条运行中的会话'">{{sessionRunCount}}</span>
        </button>
      </nav>
    </div>
    <div class="topbar-right">
      <div class="agent-stack">
        <button v-for="agent in agents" :key="agent" class="agent-avatar" :aria-label="label(agent)" :data-tip="'用 '+label(agent)+' 打开'" @click="openAgent($event,agent)">
          <AgentIcon :agent="agent" :size="20" />
        </button>
      </div>
      <span class="hairline-v"></span>
      <div class="icon-bar">
        <button class="icon-btn" title="更多工作区操作" @click="workspaceMenu($event,current!)"><Icon name="more"/></button>
        <button class="icon-btn" title="刷新当前工作区" :disabled="busy" :class="{'is-spinning':busy}" @click="refresh()"><Icon name="refresh"/></button>
      </div>
    </div>
  </header>
  <div v-if="statusError" class="warn">{{statusError}} <IconButton icon="refresh" label="重试" @click="refresh()"/></div>
  <div class="content-slot">
    <Overview v-if="where.tab==='概览'"/>
    <div v-else class="split-view" :style="{'--mid': width+'px'}">
      <Sessions v-if="where.tab==='会话'"/>
      <template v-else>
        <div class="mid-pane">
          <Changes v-if="where.tab==='变更'"/>
          <Files v-else/>
        </div>
        <Preview/>
      </template>
      <div class="grip" @pointerdown="resize"></div>
    </div>
  </div>
</template>
