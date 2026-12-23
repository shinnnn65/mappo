import type { FeedMessage, MessagePhase, Session, Transcript } from './bridge'

export interface Reply {
  text: string
  phase?: MessagePhase
  complete?: boolean
}

export interface Stream {
  prompt: string
  turn: string
  after?: string
  replies: Map<string, Reply>
}

export function capabilities(session: Session, serverAvailable: boolean) {
  const openThread = session.agent === 'codex' &&
    /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(session.nativeID)
  return { openThread, send: openThread && serverAvailable && !!session.roots.length }
}

export function mergeWindow(before: Transcript, next: Transcript): Transcript {
  if (!next.append) return next
  const byId = new Map(before.messages.map(m => [m.id, m]))
  for (const message of next.messages) byId.set(message.id, message)
  return {...before, cursor:next.cursor, clipped:before.clipped || next.clipped || byId.size > 100,
    messages:[...byId.values()].slice(-100)}
}

// Only compare within the native turn or after the record visible at send time.
// Equal prompts in earlier turns must remain independent.
export function reconcile(history: FeedMessage[], stream?: Stream): FeedMessage[] {
  if (!stream) return history
  const {turn, prompt, after, replies} = stream
  const boundary = after ? history.findIndex(m => m.id === after) : -1
  let start = turn ? history.findIndex(m => m.turn === turn) : -1
  if (start < 0 || history[start].role !== 'user') {
    const user = history.findIndex((m,i) => i > boundary && !m.turn &&
      m.role === 'user' && m.text.trim() === prompt.trim())
    if (user >= 0 && (!after || boundary >= 0) && (start < 0 || user < start)) start = user
  }
  const key = 'live:' + turn + ':'
  const messages = history.slice()
  if (start < 0) start = messages.length
  if (messages[start]?.role !== 'user') {
    messages.splice(start, 0, {role:'user', text:prompt, id:key+'prompt', turn})
  }
  const tail = messages.slice(start+1)
  if (tail.some(m => m.role === 'user' || (turn && m.turn && m.turn !== turn))) return history
  const positions = new Map(tail.map((m,i) => [m.item, i]))
  const merged = messages.slice(0,start+1)
  let index = 0
  for (const [item, reply] of replies) {
    const match = positions.get(item)
    if (match !== undefined) {
      // Out-of-order completions keep the order already recorded on disk.
      if (match < index) continue
      merged.push(...tail.slice(index,match))
      index = match
    }
    const prev = tail[index]
    if (prev && (match !== undefined || (!prev.item && (prev.text.startsWith(reply.text) ||
        reply.text.startsWith(prev.text))))) {
      merged.push(reply.complete || reply.text.length >= prev.text.length
        ? {...prev, text:reply.text, phase:reply.phase || prev.phase} : prev)
      index++
    } else {
      merged.push({id:key+'reply:'+item, turn, item, text:reply.text,
        phase:reply.phase, role:'assistant'})
    }
  }
  return merged.concat(tail.slice(index))
}

interface FeedGroup {
  role: 'user' | 'agent'
  messages: FeedMessage[]
}

export function groupFeed(messages: FeedMessage[]) {
  const groups: FeedGroup[] = []
  for (const message of messages) {
    const last = groups.at(-1)
    const prior = last?.messages.at(-1)
    if (message.role === 'assistant' && last?.role === 'agent' &&
        !(prior?.turn && message.turn && prior.turn !== message.turn)) {
      last.messages.push(message)
    } else {
      groups.push({role:message.role === 'user' ? 'user' : 'agent', messages:[message]})
    }
  }
  return groups
}
