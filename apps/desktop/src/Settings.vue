<script setup lang="ts">
import { computed, ref, reactive, watch } from 'vue'
import { request, type HookConfig, type Workspace } from './bridge'
import { settings, saved, detected, workspaceName, current, workspaces, openWorkspace, revealWorkspace, prefs, defaults, choose, edit, discover, discovering,
  agents, hookAgents, label, tabs, toast, configPath, hookReceipts, clearHookState,
  organized, openOrganizer, resetOrganizeRules, resetWorkspaceLibrary, activeDotComparison,
  adjustZoom, setZoom, ZOOM_STEP, MIN_ZOOM, MAX_ZOOM } from './workbench'
import { confirmAction } from './menu'
import AgentIcon from './AgentIcon.vue'
const query = ref('')
const sections = [
  ['常规','sliders','默认应用、变更显示与文件监听','默认 刷新 恢复 工作区 视图 变更 列表 平铺 文件树 agent cursor codex antigravity'],
  ['外观','sun','窗口主题与会话阅读字号','浅色 深色 跟随系统 字体 对话 appearance theme'],
  ['键盘快捷键','grid','应用内的键盘操作','搜索 前进 后退 设置 刷新 shortcut'],
  ['Agent Hooks','chat','按应用管理会话状态 Hooks','agent hooks 集成 capability 能力 支持 会话 codex cursor antigravity codebuddy'],
  ['工作区','folder','已保存的工作区与本地目录扫描','导入 编辑 移除 workspace 会话 能力 agent'],
  ['隐私与存储','shield','本地配置、数据和偏好','清除 缓存 重置 privacy'],
  ['关于','info','Mappo 版本与架构','about']
]
const shortcuts = [
  ['打开目录','⌘O'],['搜索工作区','⌘K'],['刷新当前工作区','⌘R'],['重新扫描工作区','⇧⌘R'],
  ['切换一级视图','⌘1 – ⌘4'],['后退 / 前进','⌘[ / ⌘]'],['上一项 / 下一项变更','K / J'],
  ['放大 / 缩小 / 实际大小','⌘+ / ⌘- / ⌘0'],
  ['发送会话消息','⌘↩'],['打开设置','⌘,'],['返回应用','Esc']
]
const groups = computed(() => [
  {title:'应用',items:sections.slice(0,4)},
  {title:'数据与隐私',items:sections.slice(4,6)},
  {title:'其他',items:sections.slice(6)}
].map(g => ({...g,items:g.items.filter(s=>s.join(' ').toLowerCase().includes(query.value.trim().toLowerCase()))})).filter(g=>g.items.length))
const section = computed(() => sections.find(s=>s[0]===settings.value)!)
const hooks = reactive<Record<string, HookConfig | undefined>>({})
const expanded = reactive(new Set<string>())
function expand(agent:string) {
  if (expanded.has(agent)) return expanded.delete(agent)
  expanded.add(agent)
  if (!hooks[agent] && !pending.has(agent)) void syncHook(agent)
}
function timestamp(agent:string, event:HookConfig['events'][number]) {
  return Math.max(hookReceipts.get(agent+':'+event.name) || 0, event.received || 0)
}
function received(agent:string, event:HookConfig['events'][number]) {
  const time = timestamp(agent,event)
  return time ? new Date(time).toLocaleString() : ''
}
function hookSummary(agent:string) {
  const config = hooks[agent]
  if (!config) return '正在读取配置…'
  const count = config.events.filter(e=>e.installed).length
  if (!count) return '未开启'
  if (!config.enabled) return '未完整启用 · 已配置 '+count+' / '+config.events.length+' 项'
  const last = Math.max(...config.events.map(e=>timestamp(agent,e)))
  return '已配置 '+count+' 项 · '+(last ? '最近收到 '+new Date(last).toLocaleString() : '暂无接收记录')
}
const pending = reactive(new Set<string>())
const hookErrors = reactive<Record<string, string>>({})
const installed = (agent:string) => !!hooks[agent]?.events.some(event => event.installed)
// 桌面端「会话」与 hooks.py 均只覆盖 agents（cursor/codex/antigravity）。
// 会话读取另在 CLI / Web 支持 CodeBuddy；续聊目前只有 Codex 走 App Server。
const capabilities = computed(() => agents.map(agent => ({
  agent, name: label(agent,false),
  sessions: true, send: agent === 'codex', hooks: hookAgents.includes(agent)
})))
async function syncHook(agent:string, enabled?:boolean) {
  if (pending.has(agent)) return
  pending.add(agent)
  hookErrors[agent] = ''
  try {
    hooks[agent] = await request(enabled === undefined ? 'hookStatus' : 'configureHook','',{agent,enabled})
    if (enabled) expanded.add(agent)
    if (enabled === false) {
      clearHookState(agent)
      expanded.delete(agent)
    }
  } catch (error) {
    hookErrors[agent] = String(error)
  } finally {
    pending.delete(agent)
  }
}
async function removeHook(agent:string) {
  await syncHook(agent,false)
  if (!hookErrors[agent]) {
    expanded.delete(agent)
    toast('已移除 '+label(agent,false)+' 的 Mappo 注入')
  }
}
function confirmRemove(agent:string) {
  confirmAction('移除 '+label(agent,false)+' 的注入？',
    '从 '+hooks[agent]?.path+' 中删除 Mappo 写入的全部 Hooks 条目并清除本机状态快照，其他应用的 Hooks 不受影响，之后可重新开启。',
    () => removeHook(agent))
}
watch(settings, name => {
  if (name === 'Agent Hooks') hookAgents.forEach(agent => syncHook(agent))
}, {immediate:true})
function forget(w:Workspace) {
  confirmAction('移除工作区？','仅从已保存列表中移除「'+workspaceName(w)+'」，保留本地目录和文件。',async () => {
    saved.value=await request('forget','',{id:w.id})
    delete prefs.workspaceNames[w.id]
    for (const space of prefs.spaces) space.members = space.members.filter(id => id !== w.id)
    if (current.value?.id===w.id) openWorkspace(workspaces.value[0])
    toast('已移除工作区')
  })
}
function reset() {
  confirmAction('重置应用偏好？','恢复默认外观、应用、变更显示、启动、监听和整理规则，保留已保存的工作区与整理决定。',() => {
    Object.assign(prefs,defaults)
    resetOrganizeRules()
    void setZoom(1,false)
    toast('已重置应用偏好')
  })
}
function confirmInitialize() {
  confirmAction(
    '初始化全部工作区？',
    '将清空 Mappo 中已保存的工作区、自定义空间、本地别名和全部整理决定，恢复默认整理规则，并立即重新扫描进入首次引导。不会修改磁盘文件、Git 仓库、会话记录或各 Agent 原生配置。',
    () => resetWorkspaceLibrary()
  )
}
</script>
<template>
  <aside class="sidebar">
    <div class="sidebar-chrome" data-tauri-drag-region></div>
    <button class="settings-back" @click="settings=''"><Icon name="arrowLeft"/>返回应用</button>
    <div class="sidebar-search-row"><div class="search-box"><Icon name="search"/><input v-model="query" type="search" placeholder="搜索设置" @keydown.esc="query && ($event.stopPropagation(),query='')"></div></div>
    <div class="sidebar-list">
      <div v-for="group in groups" :key="group.title">
        <div class="ws-group-title">{{group.title}}</div>
        <button class="settings-nav-item" v-for="[name,icon] in group.items" :key="name"
          :class="{'is-active':settings===name}" @click="settings=name"><Icon :name="icon"/>{{name}}</button>
      </div>
      <small v-if="!groups.length">未找到匹配的设置项</small>
    </div>
  </aside>
  <section class="main-card">
    <div class="settings-scroll view-fade" :key="settings" data-tauri-drag-region>
      <div class="settings-col">
        <div><h2>{{settings}}</h2><p class="sub">{{section[2]}}</p></div>
        <div class="settings-card" v-if="settings==='常规'">
          <label class="settings-row"><div><strong>默认打开应用</strong><span>新会话草稿的默认目标</span></div>
            <select v-model="prefs.defaultAgent"><option v-for="a in agents" :key="a" :value="a">{{label(a)}}</option></select>
          </label>
          <label class="settings-row"><strong>新工作区默认视图</strong>
            <select v-model="prefs.defaultBrowserMode"><option v-for="t in tabs" :key="t">{{t}}</option></select>
          </label>
          <div class="settings-row"><div><strong>变更显示形式</strong><span>默认以目录层级显示，也可按工作树与状态平铺</span></div>
            <div class="seg"><button :class="{'is-active':prefs.changeView==='tree'}" @click="prefs.changeView='tree'">文件树</button><button :class="{'is-active':prefs.changeView==='flat'}" @click="prefs.changeView='flat'">平铺</button></div>
          </div>
          <div class="settings-row"><strong>启动时恢复上次工作区</strong>
            <button class="toggle" role="switch" :aria-checked="prefs.restoreLastWorkspace" :class="{'is-on':prefs.restoreLastWorkspace}" @click="prefs.restoreLastWorkspace=!prefs.restoreLastWorkspace"></button>
          </div>
          <div class="settings-row"><div><strong>自动监听文件变更</strong><span>文件发生变化时刷新 Git 状态和预览</span></div>
            <button class="toggle" role="switch" :aria-checked="prefs.watchChanges" :class="{'is-on':prefs.watchChanges}" @click="prefs.watchChanges=!prefs.watchChanges"></button>
          </div>
        </div>
        <div class="settings-card" v-else-if="settings==='外观'">
          <div class="settings-row"><strong>外观模式</strong>
            <div class="seg"><button v-for="a in ['系统','浅色','深色']" :key="a" :class="{'is-active':prefs.appearance===a}" @click="prefs.appearance=a">{{a==='系统'?'跟随系统':a}}</button></div>
          </div>
          <label class="settings-row"><strong>对话正文字号</strong>
            <select v-model.number="prefs.chatFontSize"><option value="13">紧凑 (13)</option><option value="14">标准 (14)</option><option value="15">宽松 (15)</option></select>
          </label>
          <div class="settings-row"><div><strong>界面缩放</strong><span>也可使用 ⌘+ / ⌘- 调整，⌘0 恢复 100%</span></div>
            <div class="seg zoom-ctrl">
              <button aria-label="缩小界面" :disabled="prefs.zoom<=MIN_ZOOM" @click="adjustZoom(-ZOOM_STEP)">−</button>
              <button class="zoom-value" title="点击恢复 100%" @click="setZoom(1)">{{Math.round(prefs.zoom*100)}}%</button>
              <button aria-label="放大界面" :disabled="prefs.zoom>=MAX_ZOOM" @click="adjustZoom(ZOOM_STEP)">+</button>
            </div>
          </div>
        </div>
        <div class="settings-card" v-else-if="settings==='键盘快捷键'">
          <div v-for="[name,key] in shortcuts" :key="name" class="settings-row"><strong>{{name}}</strong><kbd>{{key}}</kbd></div>
        </div>
        <template v-else-if="settings==='Agent Hooks'">
          <div class="settings-card">
            <section v-for="agent in hookAgents" :key="agent" class="hook-group">
              <div class="settings-row">
                <button class="hook-summary grow" :aria-expanded="expanded.has(agent)" @click="expand(agent)">
                  <Icon :name="expanded.has(agent)?'chevDown':'fwd'"/>
                  <div><strong>{{label(agent,false)}}</strong><span>{{hookErrors[agent] || hookSummary(agent)}}</span></div>
                </button>
                <button class="toggle" role="switch" :aria-label="label(agent,false)+' 状态监听'"
                  :aria-checked="!!hooks[agent]?.enabled" :class="{'is-on':hooks[agent]?.enabled}"
                  :disabled="pending.has(agent) || !hooks[agent]" @click="syncHook(agent,!hooks[agent]?.enabled)"></button>
              </div>
              <div v-if="expanded.has(agent) && hooks[agent]" class="hook-details">
                <code>{{hooks[agent]?.path}}</code>
                <div class="hook-event" v-for="event in hooks[agent]?.events" :key="event.name">
                  <code>{{event.name}}</code>
                  <span :class="{received:event.installed && received(agent,event)}">
                    {{!event.installed?'未配置':received(agent,event) || '已配置 · 暂无记录'}}
                  </span>
                </div>
                <small v-if="hooks[agent]?.enabled">{{agent==='codex'?'未收到事件时，请在 Codex 审核并信任 Hooks。':'未收到事件时，请重新打开应用再试。'}}</small>
                <div v-if="installed(agent)" class="hook-actions">
                  <span>关闭开关或移除注入都会从配置文件中删除 Mappo 条目。</span>
                  <button class="action-btn danger" :disabled="pending.has(agent)" @click="confirmRemove(agent)">移除注入</button>
                </div>
              </div>
            </section>
          </div>
          <p class="sub">展开查看 Mappo 的监听项。开启时把 Mappo 命令注入对应应用的 hooks.json；关闭或「移除注入」会删除 Mappo 写入的条目，保留其他 Hooks。本机短期保留会话标识、路径和运行状态，不保存正文。每项只记录最近一次接收时间，关闭时清除。</p>
          <p class="sub">仅在本机处理会话标识、目录、事件、时间和状态，不记录对话正文。重启时最多恢复最近 15 分钟的活跃状态。</p>
        </template>
        <template v-else-if="settings==='工作区'">
          <div class="settings-card">
            <div class="settings-row">
              <div class="grow"><strong>本机工作区概览</strong><span class="tabular">工作台 {{organized.benchWorkspaces.length}} 个 · 发现 {{organized.discovered.length}} 个 · 已纳入 {{organized.included.length}} 个</span></div>
              <button class="action-btn" @click="choose">选择目录…</button>
              <button class="action-btn" :disabled="discovering" @click="discover(false)">重新扫描</button>
            </div>
          </div>
          <div class="settings-card">
            <div class="settings-row"><div><strong>整理规则</strong><span>控制「发现」「已纳入」「已忽略」的分流方式，修改后立即重算</span></div></div>
            <div class="settings-row">
              <div><strong>新发现处理方式</strong><span>未加入工作台的自动发现记录放入底部「发现」，或直接显示在工作台</span></div>
              <div class="seg">
                <button :class="{'is-active':prefs.organize.rules.newToInbox}" @click="prefs.organize.rules.newToInbox=true">放入「发现」</button>
                <button :class="{'is-active':!prefs.organize.rules.newToInbox}" @click="prefs.organize.rules.newToInbox=false">直接显示在工作台</button>
              </div>
            </div>
            <div class="settings-row">
              <div><strong>自动纳入已被包含的记录</strong><span>全部目录已被工作台中的某个工作区包含（不区分顺序）时自动纳入，不重复占侧栏或亮角标；仅作用于未加入的发现记录</span></div>
              <button class="toggle" role="switch" :aria-checked="prefs.organize.rules.autoSubsume" :class="{'is-on':prefs.organize.rules.autoSubsume}" @click="prefs.organize.rules.autoSubsume=!prefs.organize.rules.autoSubsume"></button>
            </div>
            <div class="settings-row">
              <div><strong>自动忽略噪声与失效路径</strong><span>自动忽略 /、系统临时目录、通用主目录及磁盘已不存在的路径</span></div>
              <button class="toggle" role="switch" :aria-checked="prefs.organize.rules.filterNoise" :class="{'is-on':prefs.organize.rules.filterNoise}" @click="prefs.organize.rules.filterNoise=!prefs.organize.rules.filterNoise"></button>
            </div>
            <label class="settings-row">
              <div><strong>长期未用自动忽略阈值</strong><span>超过阈值无会话或原生活动的发现记录自动移入「已忽略」</span></div>
              <select v-model.number="prefs.organize.rules.dormantDays">
                <option :value="14">14 天</option>
                <option :value="30">30 天（默认）</option>
                <option :value="90">90 天</option>
                <option :value="0">关闭</option>
              </select>
            </label>
            <div class="settings-row">
              <div><strong>标记同 Git 远端的副本与工作树</strong><span>在「发现」列表中为同一远端 URL 的其他 clone 与关联工作树显示提示标签</span></div>
              <button class="toggle" role="switch" :aria-checked="prefs.organize.rules.clusterRemotes" :class="{'is-on':prefs.organize.rules.clusterRemotes}" @click="prefs.organize.rules.clusterRemotes=!prefs.organize.rules.clusterRemotes"></button>
            </div>
            <div class="settings-row">
              <div class="grow"><span class="tabular">当前结果：发现 {{organized.discovered.length}} · 工作台 {{organized.benchWorkspaces.length}} · 已纳入 {{organized.included.length}} · 已忽略 {{organized.ignored.length}} · 活跃角标 {{activeDotComparison.raw}} → {{activeDotComparison.shown}}</span></div>
            </div>
            <div class="settings-row support-links">
              <button class="action-btn" @click="openOrganizer('discovered')">管理发现</button>
              <button class="action-btn" @click="openOrganizer('included')">查看已纳入 ({{organized.included.length}})</button>
              <button class="action-btn" @click="openOrganizer('ignored')">查看已忽略 ({{organized.ignored.length}})</button>
              <button class="link-btn" @click="openOrganizer('discovered', true)">重新进入首次引导</button>
              <button class="action-btn danger" :disabled="discovering" @click="confirmInitialize">一键初始化…</button>
            </div>
          </div>
          <div class="settings-card">
            <div class="settings-row"><div><strong>支持的应用</strong><span>Mappo 可扫描的 Agent 及其会话、续聊与 Hooks 能力</span></div></div>
            <div class="capability-row" v-for="item in capabilities" :key="item.agent">
              <div class="capability-agent"><AgentIcon :agent="item.agent" :size="18"/><strong>{{item.name}}</strong></div>
              <div class="capability-tags">
                <span class="capability-tag" :class="{'is-muted':!item.sessions}">会话 {{item.sessions ? '✓' : '—'}}</span>
                <span class="capability-tag" :class="{'is-muted':!item.send}">续聊 {{item.send ? '✓' : '—'}}</span>
                <span class="capability-tag" :class="{'is-muted':!item.hooks}">Hooks {{item.hooks ? '✓' : '—'}}</span>
              </div>
            </div>
            <div class="settings-row support-note"><span>「会话」可在会话页浏览历史，「续聊」可从 Mappo 直接向原 Codex 会话发送，「Hooks」可接收运行状态。DeepSeek Harness 的运行状态直接读取其会话投影缓存（不是 Hook 注入）。CLI / Web 的会话交接还支持 CodeBuddy；工作区扫描另覆盖 Claude Code、CodeBuddy、WorkBuddy、VS Code、Trae 等更多工具。</span></div>
          </div>
          <div class="settings-card">
            <div v-for="w in saved" :key="w.id" class="settings-row">
              <div class="grow truncate"><strong>{{workspaceName(w)}}</strong><span :title="w.roots.join(', ')">{{w.roots.length}} 个目录 · {{w.roots[0]}}</span></div>
              <button class="link-btn" @click="settings='';revealWorkspace(w)">打开</button>
              <button @click="edit(w)">编辑</button><button class="danger" @click="forget(w)">移除</button>
            </div>
            <div v-if="!saved.length" class="settings-row">还没有手动保存的工作区</div>
          </div>
        </template>
        <div class="settings-card" v-else-if="settings==='隐私与存储'">
          <div class="settings-row"><div><strong>会话与草稿</strong><span>Mappo 按需读取本地记录，草稿只保留在内存。可直接对话的 Codex 会话由本机 Codex 发送并保存到原会话；其他会话可复制上下文并交给目标应用。</span></div></div>
          <div class="settings-row"><div><strong>工作区记录</strong><span>{{configPath}}</span></div><button class="action-btn" @click="request('settings')">显示位置</button></div>
          <div class="settings-row"><strong>多目录工作区配置目录</strong><button class="action-btn" @click="request('generated')">显示位置</button></div>
          <div class="settings-row"><strong>清除上次工作区记录</strong><button class="action-btn" @click="prefs.lastWorkspace='';toast('已清除上次工作区记录')">清除</button></div>
          <div class="settings-row"><strong>重置应用偏好</strong><button class="action-btn danger" @click="reset">重置…</button></div>
        </div>
        <div v-else class="settings-card">
          <div class="settings-row"><strong>Mappo Desktop</strong><span>0.1.0</span></div>
          <div class="settings-row">Tauri 2 · Rust · Vue 3 · TypeScript</div>
        </div>
      </div>
    </div>
  </section>
</template>
