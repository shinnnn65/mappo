import { shallowRef } from 'vue'
import {
  copy, launch, reveal, agents, label, toast, current, inspect, browse, where, edit, saved,
  fullPath, visibleSpaces, moveWorkspace, renameWorkspace, prefs, benchWorkspaces, mergeModal,
  moveWorkspaceToSpace, ignoreWorkspaceItem, removeFromWorkbench
} from './workbench'
import { nameOf, type Tree, type Workspace } from './bridge'

type Run = () => unknown
export type Action = { title: string; hint?: string; icon?: string; checked?: boolean; separator?: boolean } &
  ({ run: Run } | { submenu: Action[] })
export const separator: Action = { title: '', separator: true, run: () => {} }
export const menu = shallowRef<{ x:number; y:number; width?: number; actions: Action[] }>()
export function show(event: MouseEvent, actions: Action[], width = 274) {
  const rect = (event.currentTarget as HTMLElement).getBoundingClientRect()
  const context = event.type === 'contextmenu'
  menu.value = {
    x: Math.max(8, Math.min(innerWidth - width - 10, context ? event.clientX : rect.left)),
    y: Math.max(8, Math.min(innerHeight - Math.min(340, actions.length * 37 + 18), context ? event.clientY : rect.bottom + 5)),
    width,
    actions
  }
}
export async function perform(run: Run) {
  menu.value = undefined
  try { await run() } catch (error) { toast(String(error)) }
}
export function workspaceMenu(event: MouseEvent, item: Workspace) {
  const items = visibleSpaces.value.find(g => g.sort === 'manual' && g.items.includes(item))?.items || []
  const index = items.indexOf(item)
  const otherSpaces = prefs.spaces.filter(space => !space.members.includes(item.id) &&
    !(space.id === 'default' && prefs.spaces.every(s => !s.members.includes(item.id))))
  const actions: Action[] = [
    {title:'重命名工作区…', run: () => renameWorkspace(item)},
    ...(item === current.value ? [{title:'在文件管理器中显示', run: () => reveal()}] : []),
    {title:'复制目录列表', run: () => copy(item.roots.join('\n'))},
    {title:'编辑工作区…', run: () => edit(item)},
    ...(benchWorkspaces.value.length > 1
      ? [{title:'并入其他工作区…', run: () => { mergeModal.value = { kind: 'workspace', sourceId: item.id } }}]
      : []),
    ...(otherSpaces.length > 0
      ? [{title:'移入空间', submenu: otherSpaces.map(space => ({
          title: space.name,
          run: () => moveWorkspaceToSpace(item.id, space.id)
        }))}]
      : []),
    ...(index > 0 ? [{title:'上移', run: () => moveWorkspace(item.id, items[index-1].id)}] : []),
    ...(index >= 0 && index < items.length - 1 ? [{title:'下移', run: () => moveWorkspace(item.id, items[index+1].id, true)}] : [])
  ]
  const isSaved = saved.value.some(w => w.id === item.id)
  if (!isSaved) {
    const editIdx = actions.findIndex(a => a.title === '编辑工作区…')
    if (editIdx >= 0) actions[editIdx].title = '保存为工作区…'
  }
  actions.push(separator)
  if (!isSaved && prefs.organize.rules.newToInbox) {
    actions.push({title:'移回「发现」', run: () => removeFromWorkbench(item.id)})
  }
  actions.push({title:'忽略工作区', run: () => ignoreWorkspaceItem(item.id)})
  show(event, actions)
}
export function openAgent(event: MouseEvent, agent: string) {
  const roots = current.value!.roots
  if (agent !== 'codex' || roots.length === 1) return launch(agent)
  show(event, roots.map(root => ({title:nameOf(root), hint:root, run:() => launch(agent,root)})))
}
export function pathMenu(event: MouseEvent, root: string, path = '') {
  show(event, [
    ...agents.filter(agent => !path || (agent !== 'codex' && agent !== 'dsh')).map(agent => ({
      title:'用 ' + label(agent) + ' 打开', run: () => launch(agent,root,path)
    })),
    { title:'在文件管理器中显示', run: () => reveal(root,path) },
    { title:'复制路径', run: () => copy(fullPath(root,path)) }
  ])
}
export function treeMenu(event: MouseEvent, members: Tree[]) {
  show(event, members.filter(t => !t.error).map(t => ({
    title: (t.linked ? '工作树' : '当前') + ' · ' + t.branch + ' · ' + t.changes.length,
    hint:t.root, run: () => where.tab === '文件' ? browse(t.root) : inspect(t)
  })))
}
export function branchMenu(event: MouseEvent, tree: Tree) {
  show(event, [
    { title:'复制分支名', run: () => copy(tree.branch) },
    { title:'复制工作树路径', run: () => copy(tree.root) }
  ])
}
export const confirmation = shallowRef<{ title:string; detail:string; run:Run }>()
export function confirmAction(title:string, detail:string, run:Run) {
  confirmation.value = {title,detail,run}
}
