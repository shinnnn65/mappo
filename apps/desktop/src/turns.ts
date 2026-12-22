import { reactive, ref } from 'vue'
import { request, type Session, type TurnEvent } from './bridge'
import { drafts, isActive, refreshActivity, runKey, runs, toast, updateRun } from './workbench'

interface Turn {
  session: Session
  workspace: string
  prompt: string
  turn: string
  replies: Map<string, string>
  approvals: Map<string, string>
}
export const turns = reactive(new Map<string, Turn>())
export const canSend = ref(false)
export const occupied = reactive(new Set<string>())

export function receive(id: string, event: TurnEvent) {
  const live = turns.get(id)
  if (!live) return
  if (event.type === 'started') {
    live.turn = event.turn
    if (drafts.get(id) === live.prompt) drafts.delete(id)
  } else if (event.type === 'delta') {
    live.replies.set(event.item, (live.replies.get(event.item) || '') + event.text)
    return
  } else if (event.type === 'message') {
    live.replies.set(event.item, event.text)
    return
  } else if (event.type === 'approval') {
    const entries = Object.entries(event.details).filter(([,value]) => value != null)
    live.approvals.set(event.key, entries.map(([key,value]) =>
      key + ' · ' + (typeof value === 'string' ? value : JSON.stringify(value,null,2))).join('\n'))
  } else if (event.type === 'resolved') {
    live.approvals.delete(event.key)
  }
  updateRun({...live.session, time:Date.now(), turn:live.turn,
    status:live.approvals.size ? 'waitingApproval' : 'running'})
}

export async function connectTurns() {
  await window.__TAURI__.event.listen('codex-turn', ({payload}) => receive(payload.id, payload.event))
  canSend.value = await request('canSend')
}

export async function sendTurn(session: Session, workspace: string, prompt: string) {
  const id = session.id
  if (turns.has(id) || isActive(runs.get(runKey(session))?.status)) return
  occupied.delete(id)
  turns.set(id, {session, workspace, prompt, turn:'', replies:new Map(), approvals:new Map()})
  try {
    const result = await request('sendTurn', workspace, {id, name:prompt})
    if (result.status === 'busy') {
      occupied.add(id)
      return
    }
    updateRun({...session, time:Date.now(), status:result.status})
    if (result.status === 'completed' && drafts.get(id) === prompt) drafts.delete(id)
    if (result.status === 'failed') toast('Codex 执行失败，请打开原会话查看')
  } catch (reason) {
    if (turns.get(id)?.turn) runs.delete(runKey(session))
    toast(String(reason))
  } finally {
    turns.delete(id)
    void refreshActivity()
  }
}

export async function respond(live: Turn, key?: string, enabled = false) {
  try {
    await request(key ? 'approveTurn' : 'interruptTurn', live.workspace,
      {id:live.session.id, group:key, enabled})
  } catch (reason) {
    toast(String(reason))
  }
}
