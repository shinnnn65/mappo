<script setup lang="ts">
import IconButton from './IconButton.vue'
import { computed, ref, watch } from 'vue'
import { request, nameOf, type Session } from './bridge'
import { agents, label, current, prefs, roots, rootLabel, drafts, copy, launch, contains, where, go, treeAt, inspect, browse, sessionVersion, currentActivity,
  registerSessions, sessionListVersion, isActive } from './workbench'
import { separator, show } from './menu'
import { canSend, occupied, sendTurn, respond } from './turns'
import { usePreview } from './usePreview'
import AgentIdentity from './AgentIdentity.vue'
import RunStatus from './RunStatus.vue'
import { useConversation } from './useConversation'
import { capabilities } from './feed'
import SessionList from './SessionList.vue'
import ConversationFeed from './ConversationFeed.vue'
import ChatComposer from './ChatComposer.vue'

const query = ref('')
const agent = ref('')
const width = ref<number>()
const destination = ref(prefs.defaultAgent)
const newRoot = ref(where.filter || where.root)
const { content: sessions, message: error, load: list } = usePreview<Session[]>()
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
const { content, message, read, messages, context, status, live } = useConversation(selected)
const actions = computed(() => selected.value && capabilities(selected.value,canSend.value))
const openLabel = computed(() => actions.value?.openThread ? '打开原会话' :
  target.value === 'cursor' && path.value ? '用 Cursor 打开目录' : '打开 ' + label(target.value,false))
const handoffLabel = computed(() => '复制并打开 '+label(target.value,false))
const approval = computed(() => live.value?.approvals.entries().next().value)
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
watch([scope, sessionVersion, sessionListVersion, currentActivity], reload, { immediate: true })
watch(sessions, items => { if (items) registerSessions(items) })
function compose() {
  newRoot.value=where.filter || where.root
  destination.value=prefs.defaultAgent
  go({session:'new'})
}
function open() {
  return launch(target.value, path.value, '', selected.value?.id)
}
function send() {
  if (selected.value && current.value && content.value) {
    return sendTurn(selected.value, current.value.id, draft.value, content.value.messages.at(-1)?.id)
  }
}
async function copyAndOpen() {
  const args = [target.value, path.value, '', selected.value?.id] as const
  await copy(draft.value || context.value)
  await launch(...args)
}
async function copyAndOpenTarget() {
  const text = context.value
  const args = [target.value, path.value, '', selected.value?.id] as const
  await copy(text)
  await launch(...args)
}
function copyMenu(event:MouseEvent) {
  show(event, [
    {title:'复制上下文', run: () => copy(context.value)},
    separator,
    ...(path.value ? [{title:handoffLabel.value, run:copyAndOpenTarget}] : [])
  ], 210)
}
</script>
<template>
  <SessionList v-model:agent="agent" v-model:query="query" :filtered="filtered" :selected="selected?.id"
    :error="error" :following="!!content?.cursor" @compose="compose" @reload="reload" />
  <article class="detail-pane">
    <template v-if="selected || composing">
      <div v-if="selected" class="detail-head stacked">
        <div class="flex icon-bar">
          <AgentIdentity :agent="target" :size="20" />
          <strong class="truncate grow" :title="selected.title">{{selected.title}}</strong>
          <RunStatus :status="status" />
          <IconButton v-if="content" icon="copy" label="复制上下文" aria-haspopup="menu" @click="copyMenu"/>
          <IconButton icon="external" :label="openLabel" @click="open"/>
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
        <IconButton icon="external" :label="'打开 '+label(target)" :disabled="!newRoot" @click="open"/>
      </div>
      <ConversationFeed v-else-if="content && selected" :key="selected.id" :agent="target" :status="status"
        :content="content" :messages="messages" :live="!!live" @width="width=$event" />
      <div v-else class="empty">{{message}}<IconButton v-if="message!=='读取中…'" icon="refresh" label="重试" @click="read()"/></div>
      <ChatComposer v-if="selected" :key="selected.id" v-model="draft" :name="label(target,false)" :width="width"
        :sendable="!!actions?.send" :blocked="!content || isActive(status)"
        :busy-elsewhere="occupied.has(selected.id)" :live="!!live" :approval="approval"
        @send="send" @open-draft="copyAndOpen"
        @stop="live && respond(live)" @approve="(key,enabled) => live && respond(live,key,enabled)" />
    </template>
    <div v-else class="empty">选择会话</div>
  </article>
</template>
