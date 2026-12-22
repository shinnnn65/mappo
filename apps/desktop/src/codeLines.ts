// File metadata and hunk headers have no line numbers. A content line can
// itself start with +++ or ---, so interpret signs only inside a hunk.
export function codeLines(text: string, diff: boolean, untracked: boolean) {
  const raw = text.split(/\r?\n/)
  if (!raw.at(-1)) raw.pop()
  if (diff && !untracked) {
    const first = raw.findIndex(line => line.startsWith('@@ '))
    if (first > 0 && raw.slice(0, first).every(line => /^(diff --git |index |--- |\+\+\+ )/.test(line))) {
      raw.splice(0, first)
    }
  }

  let oldLine = 0
  let newLine = 1
  let inHunk = untracked
  let added = 0
  let removed = 0
  const lines = raw.map((line, index) => {
    if (!diff) return { old: '', num: index + 1, sign: '', text: line, kind: 'is-plain' }
    const header = line.match(/^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@/)
    if (header) {
      oldLine = Number(header[1])
      newLine = Number(header[2])
      inHunk = true
    }
    const sign = line[0]
    if (!inHunk || !['+', '-', ' '].includes(sign)) {
      return { old: '', num: '', sign: '', text: line, kind: line.startsWith('@@') ? 'is-hunk' : '' }
    }
    if (sign === '+') added++
    if (sign === '-') removed++
    return {
      old: sign === '+' ? '' : oldLine++,
      num: sign === '-' ? '' : newLine++,
      sign,
      text: line.slice(1),
      kind: sign === '+' ? 'is-add' : sign === '-' ? 'is-del' : ''
    }
  })
  return { lines, added, removed }
}
