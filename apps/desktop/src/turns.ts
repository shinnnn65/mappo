import { reactive, ref } from 'vue'
import { request, type Session, type TurnEvent } from './bridge'
import { capabilities, type Stream } from './feed'
import { drafts, isActive, refreshActivity, runKey, runs, toast, updateRun } from './workbench'

export interface Turn extends Stream {
  session: Session
  workspace: string
  approvals: Map<string, string>
  heartbeat: number
}
export const turns = reactive(new Map<string, Turn>())
export const canSend = ref(false)
export const occupied = reactive(new Set<string>())

function publish(live: Turn) {
  live.heartbeat = Date.now()
  updateRun({...live.session, time:live.heartbeat, turn:live.turn,
    status:live.approvals.size ? 'waitingApproval' : 'running'})
}

export function receive(id: string, event: TurnEvent) {
  const live = turns.get(id)
  if (!live) return
  if (event.type === 'started') {
    if (live.turn) return
    live.turn = event.turn
    if (drafts.get(id) === live.prompt) drafts.delete(id)
  } else if (event.type === 'delta' || event.type === 'message') {
    if (!live.turn || live.turn !== event.turn || typeof event.text !== 'string') return
    const previous = live.replies.get(event.item)
    if (event.type === 'message') {
      live.replies.set(event.item, {text:event.text, phase:event.phase, complete:true})
    } else if (!previous?.complete) {
      live.replies.set(event.item, {text:(previous?.text || '') + event.text})
    }
    if (Date.now() - live.heartbeat > 30000) publish(live)
    return
  } else if (event.type === 'approval') {
    const entries = Object.entries(event.details).filter(([,value]) => value != null)
    live.approvals.set(event.key, entries.map(([key,value]) =>
      key + ' · ' + (typeof value === 'string' ? value : JSON.stringify(value,null,2))).join('\n'))
  } else if (event.type === 'resolved') {
    live.approvals.delete(event.key)
  }
  publish(live)
}

// Coalesce token bursts before Vue invalidates the Markdown view. Flush on
// message completion, even if the window is hidden and frames are suspended.
const pending = new Map<string, TurnEvent[]>()
function flush(id: string) {
  const events = pending.get(id)
  pending.delete(id)
  if (events) for (const event of events) receive(id,event)
}
export async function connectTurns() {
  await window.__TAURI__.event.listen('codex-turn', ({payload:{id,event}}) => {
    if (event.type === 'delta' && !document.hidden) {
      if (!pending.has(id)) {
        pending.set(id,[])
        requestAnimationFrame(() => flush(id))
      }
      pending.get(id)!.push(event)
    } else {
      flush(id)
      receive(id,event)
    }
  })
  canSend.value = await request('canSend')
}

export async function sendTurn(session: Session, workspace: string, prompt: string, after?: string) {
  const id = session.id
  if (!prompt.trim() || !capabilities(session, canSend.value).send ||
      turns.has(id) || isActive(runs.get(runKey(session))?.status)) return
  occupied.delete(id)
  turns.set(id, {session, workspace, prompt, after, turn:'', replies:new Map(), approvals:new Map(), heartbeat:0})
  try {
    const result = await request('sendTurn', workspace, {id, name:prompt})
    if (result.status === 'busy') {
      occupied.add(id)
      return
    }
    const turn = turns.get(id)?.turn
    updateRun({...session, turn, time:Date.now(), status:result.status})
    if (!turn && result.status === 'completed' && drafts.get(id) === prompt) drafts.delete(id)
    if (result.status === 'failed') toast('Codex 执行失败，请打开原会话查看')
  } catch (reason) {
    const turn = turns.get(id)?.turn
    if (turn) updateRun({...session, turn, time:Date.now(), status:'failed'})
    toast(String(reason))
  } finally {
    flush(id)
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
