import { computed, onUnmounted, shallowRef, watch, type Ref } from 'vue'
import { request, type Session, type Transcript } from './bridge'
import { mergeWindow, reconcile, type Stream } from './feed'
import { turns } from './turns'
import { usePreview } from './usePreview'
import { current, isActive, settings, runs, runKey, sessionVersion } from './workbench'

export function useConversation(selected: Ref<Session | undefined>) {
  const { content, message, load } = usePreview<Transcript>()
  const id = computed(() => selected.value?.id)
  const status = computed(() => selected.value && runs.get(runKey(selected.value))?.status)
  const live = computed(() => id.value ? turns.get(id.value) : undefined)
  // A terminal event can arrive before the writer flushes the last JSONL record.
  const finishing = shallowRef<Stream>()
  const messages = computed(() => reconcile(content.value?.messages || [], live.value || finishing.value))
  const context = computed(() => [selected.value?.title, content.value?.summary,
    ...messages.value.slice(-6).map(m => '[' + m.role + '] ' + m.text)].filter(Boolean).join('\n\n'))

  let following = false
  let queued = false
  let disposed = false
  function read(preserve = false) {
    const key = id.value
    return load(key ? () => request('read', current.value!.id, {id:key}) : undefined, preserve)
  }
  async function follow(force = false) {
    const before = content.value
    const key = id.value
    const workspace = current.value?.id
    if (disposed || settings.value || live.value || !before || !key || !workspace ||
        (!force && (!before.cursor || document.hidden))) return
    if (following) {
      queued ||= force
      return
    }
    following = true
    try {
      const next = await request('follow', workspace, {id:key, cursor:before.cursor})
      if (!next || live.value || disposed || before !== content.value || key !== id.value || workspace !== current.value?.id) return
      if (next.append && !next.messages.length) before.cursor = next.cursor
      else content.value = mergeWindow(before, next)
    } catch {
      // Retain the last complete window while the writer replaces a file.
    } finally {
      following = false
      if (queued) {
        queued = false
        void follow(true)
      }
    }
  }
  watch(id, () => {
    finishing.value = undefined
    void read()
  }, {immediate:true})
  watch(sessionVersion, () => read(true))
  watch(live, (next, previous) => {
    finishing.value = !next && previous?.turn && previous.session.id === id.value ? previous : undefined
  })
  watch(content, () => {
    if (finishing.value && !messages.value.some(m => m.id.startsWith('live:'))) finishing.value = undefined
  })
  // The GUI may commit a database snapshot after delivering its stop hook.
  // Hook-driven reads also run in the background. Bound retries even if no
  // transcript exists yet. Unchanged files take the Rust metadata fast path.
  let retries = 0
  let tick = 0
  watch([id, () => selected.value?.updated, status, live, settings], () => {
    retries = 3
    void follow(true)
  })
  const polling = window.setInterval(() => {
    if (settings.value || live.value || following || !content.value) return
    const retry = retries > 0
    if (!retry && document.hidden) return
    if (retry) retries--
    void follow(retry || (isActive(status.value) && ++tick % 3 === 0))
  }, 1200)
  function onVisible() {
    if (!document.hidden) void follow(true)
  }
  document.addEventListener('visibilitychange',onVisible)
  window.addEventListener('focus',onVisible)
  onUnmounted(() => {
    disposed = true
    document.removeEventListener('visibilitychange',onVisible)
    window.removeEventListener('focus',onVisible)
    window.clearInterval(polling)
  })
  return { content, message, read, messages, context, status, live }
}
