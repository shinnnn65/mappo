import { shallowRef } from 'vue'
import { copy, launch, reveal, agents, label, toast, current, inspect, browse, where, edit, saved, fullPath } from './workbench'
import { nameOf, type Tree, type Workspace } from './bridge'

export interface Action { title: string; run: () => unknown; hint?: string }
export const menu = shallowRef<{ x:number; y:number; actions: Action[] }>()
export function show(event: MouseEvent, actions: Action[]) {
  const rect = (event.currentTarget as HTMLElement).getBoundingClientRect()
  const context = event.type === 'contextmenu'
  menu.value = {
    x: Math.min(innerWidth - 284, context ? event.clientX : rect.left),
    y: Math.max(8, Math.min(innerHeight - Math.min(340, actions.length * 37 + 18), context ? event.clientY : rect.bottom + 5)),
    actions
  }
}
export async function perform(run: Action['run']) {
  menu.value = undefined
  try { await run() } catch (error) { toast(String(error)) }
}
export function workspaceMenu(event: MouseEvent, item: Workspace) {
  show(event, [
    ...(item === current.value ? [{title:'在文件管理器中显示', run: () => reveal()}] : []),
    {title:'复制目录列表', run: () => copy(item.roots.join('\n'))},
    {title:saved.value.some(w => w.id === item.id) ? '编辑工作区…' : '保存为工作区…', run: () => edit(item)}
  ])
}
export function openAgent(event: MouseEvent, agent: string) {
  const roots = current.value!.roots
  if (agent !== 'codex' || roots.length === 1) return launch(agent)
  show(event, roots.map(root => ({title:nameOf(root), hint:root, run:() => launch(agent,root)})))
}
export function pathMenu(event: MouseEvent, root: string, path = '') {
  show(event, [
    ...agents.filter(agent => !path || agent !== 'codex').map(agent => ({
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
export const confirmation = shallowRef<{ title:string; detail:string; run:Action['run'] }>()
export function confirmAction(title:string, detail:string, run:Action['run']) {
  confirmation.value = {title,detail,run}
}
