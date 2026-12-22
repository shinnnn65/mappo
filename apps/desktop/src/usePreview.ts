import { ref, shallowRef } from 'vue'

export function usePreview<T>() {
  const content = shallowRef<T>()
  const message = ref('')
  let version = 0
  async function load(fetch?: () => Promise<T>, preserve = false) {
    const ticket = ++version
    if (!preserve || !fetch) content.value = undefined
    message.value = fetch ? '读取中…' : ''
    if (!fetch) return
    try {
      const result = await fetch()
      if (ticket === version) content.value = result
    } catch (reason) {
      if (ticket === version) {
        content.value = undefined
        message.value = String(reason)
      }
      return
    }
    if (ticket === version) message.value = ''
  }
  return { content, message, load }
}
