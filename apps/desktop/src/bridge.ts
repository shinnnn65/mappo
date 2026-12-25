export interface RootMeta {
  path: string
  missing: boolean
  noise: string
  gitKind: string
  branch: string
  remote: string
  parentRepo: string
}

export interface WorkspaceMeta {
  missing: boolean
  noise: string
  roots: RootMeta[]
}

export interface Workspace {
  id: string
  name: string
  roots: string[]
  sources: string[]
  activity?: string
  workspaceFile?: string
  agents?: string[]
  meta?: WorkspaceMeta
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
  variant?: string
  nativeID: string
  updated: string
  roots: string[]
}

export type RunStatus = 'running' | 'waitingApproval' | 'waitingInput' | 'completed' | 'failed' | 'interrupted'
export interface RunEvent extends Pick<Session, 'agent' | 'variant' | 'nativeID' | 'roots'> {
  hook?: string
  turn?: string
  status: RunStatus
  time: number
}

export interface HookConfig {
  enabled: boolean
  path: string
  events: { name:string; installed:boolean; received:number }[]
}

export type MessagePhase = 'commentary' | 'final_answer'
export interface FeedMessage {
  id: string
  role: 'user' | 'assistant'
  text: string
  turn?: string
  item?: string
  phase?: MessagePhase
  images?: (string | null)[]
}

export interface Transcript {
  cursor: string
  append: boolean
  summary: string
  limitations: string
  clipped: boolean
  messages: FeedMessage[]
}

export interface Entry {
  name: string
  directory: boolean
}

export type TurnEvent =
  | {type:'started'; turn:string}
  | {type:'delta' | 'message'; turn:string; item:string; text:string; phase?:MessagePhase}
  | {type:'approval'; key:string; details:Record<string, unknown>}
  | {type:'resolved'; key:string}

interface Operations {
  canSend: boolean
  sendTurn: {status:'completed' | 'failed' | 'interrupted' | 'busy'}
  interruptTurn: null
  approveTurn: null
  discover: Workspace[]
  activity: {activity: Record<string, string>; statuses: RunEvent[]}
  hookStatus: HookConfig
  configureHook: HookConfig
  follow: Transcript | null
  choose: string[] | null
  library: { items: Workspace[]; prefs: Record<string, unknown> | null; location: string }
  save: Workspace[]
  forget: Workspace[]
  clearSaved: Workspace[]
  reveal: null
  settings: null
  generated: null
  launch: null
  copy: null
  zoom: number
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
        listen(name: 'codex-turn', cb: (event: { payload: {id:string;event:TurnEvent} }) => void): Promise<() => void>
        listen(name: 'session-status', cb: (event: { payload: RunEvent }) => void): Promise<() => void>
        listen(name: 'menu-action', cb: (event: { payload: string }) => void): Promise<() => void>
      }
    }
  }
}

export function request<K extends keyof Operations>(op: K, workspace = '', args: Record<string, unknown> = {}) {
  return window.__TAURI__.core.invoke<Operations[K]>('desktop', { input: { op, workspace, ...args } })
}

export const nameOf = (path: string) => path.split(/[\\/]/).pop() || path
