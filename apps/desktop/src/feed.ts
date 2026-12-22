export interface FeedMessage {
  role: string
  text: string
  images?: (string | null)[]
}

export interface FeedGroup {
  role: 'user' | 'agent'
  messages: FeedMessage[]
  live?: boolean
}

// Native transcripts split one assistant turn into several commentary and progress
// records. Keep those records in one visual group so the agent identity appears once.
export function groupFeed(messages: FeedMessage[], live?: { prompt: string; text: string }): FeedGroup[] {
  const groups: FeedGroup[] = []
  function add(message: FeedMessage, role: FeedGroup['role'], streaming = false) {
    const last = groups.at(-1)
    if (last?.role === role && !last.live && !streaming) last.messages.push(message)
    else groups.push(streaming ? { role, messages: [message], live: true } : { role, messages: [message] })
  }
  for (const message of messages) add(message, message.role === 'user' ? 'user' : 'agent')
  if (live) {
    if (messages.at(-1)?.text !== live.prompt) add({ role: 'user', text: live.prompt }, 'user')
    add({ role: 'agent', text: live.text }, 'agent', true)
  }
  return groups
}
