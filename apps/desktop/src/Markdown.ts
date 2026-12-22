import { defineComponent, h, type VNodeChild } from 'vue'
import { marked, type Token } from 'marked'
import { request } from './bridge'

// Only create known nodes. Local documents cannot inject HTML or load remote resources.
function render(tokens: Token[]): VNodeChild[] {
  return tokens.map((token): VNodeChild => {
    const children = () => 'tokens' in token && token.tokens ? render(token.tokens) : token.raw
    switch (token.type) {
      case 'space': return null
      case 'heading': return h('h' + token.depth, children())
      case 'paragraph': return h('p', children())
      case 'text': return token.tokens ? children() : token.text
      case 'code': return h('pre', token.text)
      case 'codespan': return h('code', token.text)
      case 'br': case 'hr': return h(token.type)
      case 'em': case 'strong': case 'del': case 'blockquote': return h(token.type, children())
      case 'image': return token.text
      case 'link':
        if (!/^https?:\/\//i.test(token.href)) return children()
        return h('button', { class: 'link', title: token.href, onClick: () => request('link','',{path:token.href}) }, children())
      case 'list': return h(token.ordered ? 'ol' : 'ul', token.items.map((item: Token) =>
        h('li', 'tokens' in item && item.tokens ? render(item.tokens) : item.raw)))
      case 'table': {
        const row = (cells: { tokens: Token[] }[], tag: string) =>
          h('tr', cells.map(cell => h(tag, render(cell.tokens))))
        return h('div', { class: 'md-table-wrap' }, [
          h('table', { class:'md-table' }, [h('thead', [row(token.header, 'th')]),
            h('tbody', token.rows.map((cells: { tokens: Token[] }[]) => row(cells, 'td')))])
        ])
      }
      default: return token.raw
    }
  })
}

export default defineComponent({
  props: { text: { type: String, required: true } },
  setup(props) {
    return () => {
      try {
        return h('div', { class: 'markdown' }, render(marked.lexer(props.text)))
      } catch {
        return h('pre', props.text)
      }
    }
  }
})
