import type { Row } from './workbench'

export interface FolderNode {
  type: 'folder'
  path: string
  name: string
  children: TreeNode[]
}

export interface FileNode {
  type: 'file'
  path: string
  name: string
  rows: Row[]
}

export type TreeNode = FolderNode | FileNode

export function changeTree(rows: Row[]): TreeNode[] {
  const root: FolderNode = { type: 'folder', path: '', name: '', children: [] }
  const folders = new Map<string, FolderNode>([['', root]])
  const files = new Map<string, FileNode>()
  for (const row of rows) {
    const parts = row.change.path.split(/[\\/]/).filter(Boolean)
    if (!parts.length) continue
    let parent = root
    for (const [index, name] of parts.entries()) {
      const path = parts.slice(0, index + 1).join('/')
      if (index === parts.length - 1) {
        const file = files.get(path)
        if (file) file.rows.push(row)
        else {
          const node: FileNode = { type: 'file', path, name, rows: [row] }
          files.set(path, node)
          parent.children.push(node)
        }
        continue
      }
      let folder = folders.get(path)
      if (!folder) {
        folder = { type: 'folder', path, name, children: [] }
        folders.set(path, folder)
        parent.children.push(folder)
      }
      parent = folder
    }
  }
  return sortNodes(root.children)
}

function sortNodes(nodes: TreeNode[]): TreeNode[] {
  return nodes
    .map(node => node.type === 'folder'
      ? { ...node, children: sortNodes(node.children) }
      : node)
    .sort((a, b) => a.type === b.type
      ? a.name.localeCompare(b.name, 'zh-CN')
      : a.type === 'folder' ? -1 : 1)
}

export function changeFolders(rows: Row[]): string[] {
  const folders = new Set<string>()
  for (const row of rows) {
    const parts = row.change.path.split(/[\\/]/).filter(Boolean)
    for (let index = 1; index < parts.length; index++) folders.add(parts.slice(0, index).join('/'))
  }
  return [...folders]
}

export function treeIndent(depth: number, extra = 0) {
  return 20 + depth * 10 + extra + 'px'
}
