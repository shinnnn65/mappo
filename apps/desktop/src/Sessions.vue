<script setup lang="ts">
import { computed, nextTick, onUnmounted, ref, watch } from 'vue'
import { request, nameOf, type Session, type Transcript } from './bridge'
import { agents, label, current, prefs, roots, rootLabel, drafts, copy, launch, contains, where, go, treeAt, inspect, browse, sessionVersion, currentActivity } from './workbench'
import { show } from './menu'
import { usePreview } from './usePreview'
import Markdown from './Markdown'
import FilterPopover from './FilterPopover.vue'
import AgentIcon from './AgentIcon.vue'

const query = ref('')
const agent = ref('')
const limit = ref(100)
const scroll = ref<HTMLElement>()
const width = ref<number>()
const destination = ref(prefs.defaultAgent)
const newRoot = ref(where.filter || where.root)
const { content: sessions, message: error, load: list } = usePreview<Session[]>()
const { content, message, load } = usePreview<Transcript>()
const matches = (session:Session, root:string) => session.roots.some(path => contains(root,path))
const filtered = computed(() => (sessions.value || []).filter(item =>
  (!agent.value || item.agent === agent.value) && (!where.filter || matches(item,where.filter)) &&
  item.title.toLowerCase().includes(query.value.trim().toLowerCase())
))
const composing = computed(() => where.session === 'new')
const selected = computed(() => composing.value ? undefined :
  filtered.value.find(item => item.id===where.session) || filtered.value[0])
const path = computed(() => {
  if (!selected.value) return newRoot.value
  return where.filter || roots.value.filter(root => matches(selected.value!,root)).sort((a,b)=>b.length-a.length)[0] || ''
})
const tree = computed(() => treeAt(path.value))
const target = computed(() => selected.value?.agent || destination.value)
const thread = computed(() => target.value==='codex' && /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(selected.value?.nativeID || ''))
const context = computed(() => [selected.value?.title,content.value?.summary,
  ...(content.value?.messages.slice(-6).map(m=>'['+m.role+'] '+m.text) || [])].filter(Boolean).join('\n\n'))
const draftKey = computed(() => selected.value?.id || 'new:'+newRoot.value)
const draft = computed({
  get: () => drafts.get(draftKey.value) || '',
  set: text => drafts.set(draftKey.value,text)
})
function reload() {
  // The first row is selected implicitly until the user opens a session.
  if (!where.session && selected.value) where.session = selected.value.id
  return list(() => request('sessions', current.value!.id), true)
}
const scope = computed(() => roots.value.join('\0'))
watch([scope, sessionVersion, currentActivity], reload, { immediate: true })
watch(filtered, () => {
  limit.value = Math.max(100,filtered.value.findIndex(s=>s.id===where.session)+1)
})
function read() {
  const id = selected.value?.id
  return load(id ? () => request('read',current.value!.id,{id}) : undefined)
}
watch([() => selected.value?.id, sessionVersion], read, {immediate:true})
const observer = new ResizeObserver(([entry]) => width.value = entry.contentRect.width)
watch([content,scroll], async () => {
  await nextTick()
  observer.disconnect()
  if (scroll.value) {
    observer.observe(scroll.value)
    scroll.value.scrollTop=scroll.value.scrollHeight
  }
})
onUnmounted(() => {
  observer.disconnect()
})
function compose() {
  newRoot.value=where.filter || where.root
  destination.value=prefs.defaultAgent
  go({session:'new'})
}
function open() {
  return launch(target.value, path.value, '', selected.value?.id)
}
async function send() {
  if (!draft.value.trim()) return
  const args = [target.value, path.value, '', selected.value?.id] as const
  await copy(draft.value)
  await launch(...args)
}
function handoff(event:MouseEvent) {
  const root = path.value
  const text = context.value
  show(event,agents.filter(a=>a!==target.value).map(a=>({
    title:'复制上下文并打开 '+label(a),
    run:async () => { await copy(text); await launch(a,root) }
  })))
}
const thisYear = String(new Date().getFullYear())
function shortDate(updated:string) {
  if (updated.length >= 10 && updated.slice(0, 4) === thisYear) return updated.slice(5, 10)
  return updated.slice(0, 10)
}
</script>
<template>
  <div class="mid-pane">
    <div class="filter-row">
      <div class="search-box"><Icon name="search"/><input type="search" placeholder="搜索会话" v-model="query"></div>
      <FilterPopover label="筛选会话" :active="!!(agent || where.filter)" @clear="agent='';go({filter:''})">
        <div role="group" aria-label="筛选应用">
          <small>应用</small>
          <div class="filter-agents">
            <button class="agent-filter-btn" :aria-pressed="!agent" title="全部应用" @click="agent=''">全部</button>
            <button v-for="a in agents" :key="a" class="agent-filter-btn"
              :aria-pressed="agent===a" :aria-label="label(a,false)" :title="label(a,false)" @click="agent=agent===a?'':a">
              <AgentIcon :agent="a" :size="18" />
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
      <button class="icon-btn" aria-label="新会话" title="新会话" @click="compose"><Icon name="compose"/></button>
    </div>
    <div v-if="agent || where.filter" class="active-chips">
      <button class="chip" v-if="agent" :title="'移除 '+label(agent,false)+' 筛选'" @click="agent=''"><AgentIcon :agent="agent" :size="13" />{{label(agent,false)}}<Icon name="xmark"/></button>
      <button class="chip" v-if="where.filter" :title="where.filter" @click="go({filter:''})">{{rootLabel(where.filter)}}<Icon name="xmark"/></button>
    </div>
    <div class="mid-body">
      <button v-for="item in filtered.slice(0,limit)" :key="item.id" class="session-item"
        :title="`${label(item.agent,false)} · ${item.updated.slice(0,10)}\n${item.title || '无标题'}`"
        :class="{'is-active':selected?.id===item.id}" @click="go({session:item.id})">
        <span class="session-top">
          <AgentIcon :agent="item.agent" :size="15" />
          <span class="session-title">{{item.title || '无标题'}}</span>
          <span class="session-time">{{shortDate(item.updated)}}</span>
        </span>
        <small class="session-sub truncate">{{item.roots.map(nameOf).join(' · ')}}</small>
      </button>
      <button class="action-btn" v-if="filtered.length>limit" @click="limit+=100">加载更多</button>
      <div v-if="!filtered.length" class="empty">{{error || '没有匹配的会话'}}</div>
    </div>
    <div class="mid-footer">{{filtered.length}} 条会话<button v-if="error" @click="reload">重新读取</button><span v-else>按需只读</span></div>
  </div>
  <article class="detail-pane">
    <template v-if="selected || composing">
      <div v-if="selected" class="detail-head stacked">
        <div class="flex">
          <AgentIcon :agent="target" :size="20" />
          <strong class="truncate grow" :title="selected.title">{{selected.title}}</strong>
          <button class="action-btn" @click="open">{{thread?'打开原会话':target==='cursor' && path?'用 Cursor 打开目录':'打开 '+label(target,false)}}</button>
        </div>
        <div class="flex">
          <button class="link-btn" v-if="path" :title="path" @click="browse(path)">{{nameOf(path)}}</button>
          <button class="branch-pill" v-if="tree?.branch" :class="{linked:tree.linked}" @click="inspect(tree)">{{tree.branch}}</button>
          <small v-if="selected.branch" class="truncate">会话记录 · {{selected.branch}}</small>
        </div>
      </div>
      <div v-if="composing" class="chat-col grow">
        <h2>新会话</h2>
        <label>应用 <select v-model="destination"><option v-for="a in agents" :key="a" :value="a">{{label(a)}}</option></select></label>
        <label>目录 <select v-model="newRoot" :title="newRoot"><option v-for="r in roots" :key="r" :value="r" :title="r">{{rootLabel(r)}}</option></select></label>
      </div>
      <div v-else-if="content" ref="scroll" class="chat-scroll view-fade">
        <div class="chat-col">
          <small v-if="content.clipped">仅显示最近的会话内容，长消息已截断</small>
          <small v-if="content.limitations">{{content.limitations}}</small>
          <Markdown v-if="content.summary && !content.messages.length" :text="content.summary"/>
          <small v-if="!content.summary && !content.messages.length">暂无可读正文</small>
          <div v-for="(item,index) in content.messages" :key="index" :class="item.role==='user'?'msg-user':'msg-ai'">
            <div v-if="item.role!=='user'" class="msg-ai-label">{{label(target,false)}}</div>
            <Markdown :text="item.text"/>
          </div>
        </div>
      </div>
      <div v-else class="empty">{{message}}<button v-if="message!=='读取中…'" @click="read">重试</button></div>
      <div class="draft-wrap" :style="{width:width?width+'px':'100%'}">
        <div class="draft-col">
          <div v-if="selected && content" class="flex">
            <button class="link-btn" title="标题、摘要和最近 6 条消息" @click="copy(context)">复制上下文</button>
            <button class="link-btn" v-if="path" @click="handoff">交给其他应用 <Icon name="chevDown"/></button>
          </div>
          <form class="draft-box" @submit.prevent="send">
            <textarea v-model="draft" rows="2" :placeholder="'写下草稿，在 '+label(target,false)+' 中粘贴并发送…'"
              @keydown.meta.enter.prevent="send" @keydown.ctrl.enter.prevent="send"></textarea>
            <button class="send-btn" :disabled="!draft.trim()">复制并打开</button>
          </form>
        </div>
      </div>
    </template>
    <div v-else class="empty">选择会话</div>
  </article>
</template>
