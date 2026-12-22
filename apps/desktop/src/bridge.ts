export interface Workspace {
  id: string
  name: string
  roots: string[]
  sources: string[]
  activity?: string
  workspaceFile?: string
}

export interface Change {
  path: string
  status: string
  group: string
}

export interface Tree {
  root: string
  repo: string
  branch: string
  linked: boolean
  missing: boolean
  error: string
  partial: boolean
  changes: Change[]
}

export interface Session {
  id: string
  title: string
  agent: string
  branch?: string
  nativeID: string
  updated: string
  roots: string[]
}

export interface Transcript {
  summary: string
  limitations: string
  clipped: boolean
  messages: { role: string; text: string }[]
}

export interface Entry {
  name: string
  directory: boolean
}

interface Operations {
  discover: Workspace[]
  activity: Record<string, string>
  choose: string[] | null
  library: { items: Workspace[]; prefs: Record<string, unknown> | null; location: string }
  save: Workspace[]
  forget: Workspace[]
  reveal: null
  settings: null
  generated: null
  launch: null
  copy: null
  remove: null
  watch: boolean
  status: Tree[]
  diff: string
  list: Entry[]
  file: [string, boolean]
  link: null
  sessions: Session[]
  read: Transcript
}

declare global {
  interface Window {
    __TAURI__: {
      core: { invoke<T>(command: string, args: object): Promise<T> }
      event: {
        listen(name: 'workspace-change', cb: (event: { payload: [string, string[]] }) => void): Promise<() => void>
        listen(name: 'menu-action', cb: (event: { payload: string }) => void): Promise<() => void>
      }
    }
  }
}

export function request<K extends keyof Operations>(op: K, workspace = '', args: Record<string, unknown> = {}) {
  return window.__TAURI__.core.invoke<Operations[K]>('desktop', { input: { op, workspace, ...args } })
}

export const nameOf = (path: string) => path.split(/[\\/]/).pop() || path
