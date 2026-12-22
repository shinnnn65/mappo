<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { request, nameOf } from './bridge'
import { busy, current, where, treeAt, rows, selected, step, browse, select, fullPath, copy, repos, go, revision, incomplete } from './workbench'
import { pathMenu, treeMenu, branchMenu, show } from './menu'
import { usePreview } from './usePreview'
import CodeView from './CodeView.vue'
import Markdown from './Markdown'

const source = ref(false)
const copied = ref(false)
const tree = computed(() => treeAt(where.root))
const members = computed(() => repos.value.find(r => r.id===tree.value?.repo)?.members || [])
const diff = computed(() => where.tab==='变更')
const file = computed(() => fullPath(where.root,where.path))
const matches = computed(() => rows.value.filter(r => fullPath(r.tree.root,r.change.path)===file.value))
const markdown = computed(() => !diff.value && /\.(md|markdown|mdown|mkd)$/i.test(where.path))
const key = computed(() => JSON.stringify([where.tab,where.root,where.path,where.group]))
const stats = ref([0,0])
const { content: preview, message, load } = usePreview<{text: string; clipped: boolean}>()
const content = computed(() => preview.value?.text)
const renderVersion = ref(0)
watch(content, () => {
  renderVersion.value++
  stats.value = [0,0]
})
watch(key, () => { source.value = copied.value = false })
watch([key, revision], ([identity], [last]) => {
  const {root,path,group} = where
  if (!path || (diff.value && selected.value<0)) return load()
  const id = current.value!.id
  load(async () => {
    const [text,partial] = diff.value
      ? [await request('diff',id,{root,path,group}),false] as const
      : await request('file',id,{root,path})
    const lines = text.split('\n',4002)
    const clipped = partial || text.endsWith('… 差异已截断') || lines.length>4001 || !!lines[4000]
    return {text:lines.slice(0,4000).join('\n'),clipped}
  },identity===last)
}, {immediate:true})
async function copyPath() {
  await copy(file.value)
  copied.value = true
  setTimeout(() => copied.value=false,1500)
}
function compare(event:MouseEvent) {
  if (matches.value.length===1) return select(matches.value[0])
  show(event,matches.value.map(row => ({title:row.change.group,run:()=>select(row)})))
}
</script>
<template>
  <article class="detail-pane">
    <template v-if="where.path">
      <div class="detail-head stacked">
        <div class="flex">
          <button class="truncate" @click="pathMenu($event,where.root)" :title="where.root"><Icon name="folder"/>{{nameOf(where.root)}}</button>
          <template v-if="tree?.branch">
            <button class="branch-pill" :title="tree.root" :class="{linked:tree.linked,detached:tree.branch.startsWith('分离')}"
              @click="treeMenu($event,members)" @contextmenu.prevent="branchMenu($event,tree)">
              <span class="truncate">{{tree.linked?'工作树 · ':''}}{{tree.branch}}</span><Icon name="chevDown"/>
            </button>
          </template>
          <div class="push flex" v-if="diff">
            <small>{{ selected+1 }} / {{rows.length}}</small>
            <button class="icon-btn" title="上一项 K" :disabled="selected<1" @click="step(-1)"><Icon name="back"/></button>
            <button class="icon-btn" title="下一项 J" :disabled="selected+1>=rows.length" @click="step(1)"><Icon name="fwd"/></button>
          </div>
          <button v-else class="action-btn push" :class="{'is-done':copied}" @click="copyPath"><Icon :name="copied?'check':'copy'"/>{{copied?'已复制':'复制路径'}}</button>
        </div>
        <small v-if="tree?.linked" class="truncate">当前分支　{{members.filter(t=>!t.linked).map(t=>t.branch).join(' · ')}}</small>
        <div class="flex">
          <span class="detail-title grow" :title="file">{{where.path}}</span>
          <template v-if="diff">
            <button class="link-btn" :disabled="rows[selected]?.change.status==='D'" @click="browse(where.root,where.path)">查看文件</button>
            <button class="action-btn" :class="{'is-done':copied}" @click="copyPath">
              <span class="icon-swap"><span class="i-base"><Icon name="copy"/></span><span class="i-done"><Icon name="check"/></span></span>
              {{copied?'已复制':'复制路径'}}
            </button>
          </template>
          <button v-if="markdown" class="action-btn" @click="source=!source">{{source?'预览':'源码'}}</button>
          <button v-if="!diff && matches.length" class="link-btn" @click="compare">查看差异</button>
          <button class="icon-btn" title="文件操作" @click="pathMenu($event,where.root,where.path)"><Icon name="more"/></button>
        </div>
        <div class="flex" v-if="diff">
          <small>{{where.group}} · {{({'已暂存':'HEAD → 暂存区','未暂存':'暂存区 → 工作区','未跟踪':'新增文件','冲突':'合并冲突'} as Record<string,string>)[where.group]}}</small>
          <span v-if="where.group!=='冲突' && content" class="diff-stat"><span class="add">+{{stats[0]}}</span><span class="del">−{{stats[1]}}</span></span>
        </div>
      </div>
      <div v-if="content && markdown && !source" class="document" :key="key"><Markdown :text="content"/></div>
      <CodeView v-else-if="content" :key="renderVersion" :identity="key" :text="content" :diff="diff" :untracked="where.group==='未跟踪'" @stats="stats=$event"/>
      <div v-else class="empty">{{message || (diff?'没有文本差异':'空文件')}}</div>
      <small v-if="preview?.clipped" class="warn">预览已截断，统计仅含可见内容</small>
      <div class="mid-footer"><span class="truncate" :title="where.root">{{where.root}}</span>
        <button class="link-btn" @click="go({tab:'会话',filter:where.root,session:''})"><Icon name="chat"/>相关会话</button>
      </div>
    </template>
    <div class="empty" v-else>{{!diff?'选择文件':busy?'正在读取变更…':incomplete?'部分目录未能完整读取':'暂无变更'}}</div>
  </article>
</template>
