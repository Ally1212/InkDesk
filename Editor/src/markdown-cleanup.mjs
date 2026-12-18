import { unified } from 'unified'
import remarkParse from 'remark-parse'
import remarkGfm from 'remark-gfm'
import remarkMath from 'remark-math'

const parser = unified().use(remarkParse).use(remarkGfm).use(remarkMath).freeze()
const parse = (text) => parser.parse(text).children
const start = (node) => node.position.start.offset
const end = (node) => node.position.end.offset
const signature = (node) => JSON.stringify(node, (key, value) => key === 'position' ? undefined : value)
const lines = (text) => text.split(/\r\n|\r|\n/)

function applyEdits(text, edits) {
  const sections = []
  let offset = 0
  for (const edit of edits.sort((a, b) => a.start - b.start)) {
    sections.push(text.slice(offset, edit.start), edit.text)
    offset = edit.end
  }
  return sections.join('') + text.slice(offset)
}

function simplePipeRow(line) {
  const row = line.trim()
  // Outer pipes make the author's intent explicit when the separator row is missing.
  if (!row.startsWith('|') || !row.endsWith('|') || /[\\`\[\]<>]/u.test(row)) return null
  const cells = row.slice(1, -1).split('|').map((cell) => cell.trim())
  return cells.length >= 2 && cells.every(Boolean) ? cells : null
}

function tableSource(rows, eol, divider = rows[0].map(() => '---')) {
  const render = (row) => `| ${row.join(' | ')} |`
  return [rows[0], divider, ...rows.slice(1)].map(render).join(eol)
}

function fieldRow(line) {
  const fields = line.split(/[；;]/u).map((part) => part.trim())
  if (fields.at(-1) === '') fields.pop()
  if (fields.length < 2) return null
  const names = []
  const values = []
  for (const field of fields) {
    const match = /^([\p{L}\p{N}][\p{L}\p{N} _-]{0,19})(?:：|:[ \t]+)[ \t]*(.+)$/u.exec(field)
    if (!match || /[|\\`\[\]<>]/u.test(match[2])) return null
    names.push(match[1].trim())
    values.push(match[2].trim())
  }
  return new Set(names).size === names.length ? { names, values } : null
}

function tableFromFields(rows) {
  if (rows.length < 2) return null
  const fields = rows.map(fieldRow)
  const first = fields[0]
  if (!first || !fields.every((row) => row && JSON.stringify(row.names) === JSON.stringify(first.names))) return null
  return [first.names, ...fields.map((row) => row.values)]
}

function tableCandidate(node, raw, body, eol) {
  const rawLines = lines(raw)
  if (node.type === 'table') {
    const divider = simplePipeRow(rawLines[1])
    const rows = rawLines.filter((_, index) => index !== 1).map(simplePipeRow)
    if (divider && rows.every((row) => row?.length === divider.length)) {
      return tableSource(rows, eol, divider)
    }
  }
  if (node.type === 'paragraph') {
    const rows = rawLines.map(simplePipeRow)
    if (rows.length >= 2 && rows[0] && rows.every((row) => row?.length === rows[0].length)) {
      return tableSource(rows, eol)
    }
    const fields = tableFromFields(rawLines)
    if (fields) return tableSource(fields, eol)
  }
  if (node.type === 'list' && !node.ordered && node.children.every((item) =>
    item.checked == null && item.children.length === 1 && item.children[0].type === 'paragraph')) {
    const fields = tableFromFields(node.children.map(({ children: [item] }) => body.slice(start(item), end(item))))
    if (fields) return tableSource(fields, eol)
  }
  return null
}

function repairBlocks(body, eol) {
  const nodes = parse(body)
  const edits = []
  const expected = nodes.map(signature)

  for (const [i, node] of nodes.entries()) {
    const raw = body.slice(start(node), end(node))
    const heading = node.type === 'paragraph' && /^(#{2,6})(?=[\p{L}\p{N}])([^\r\n]+)$/u.exec(raw)
    const candidate = heading ? `${heading[1]} ${heading[2]}` : tableCandidate(node, raw, body, eol)
    if (candidate == null || candidate === raw) continue
    const [replacement, extra] = parse(candidate)
    if (extra || replacement?.type !== (heading ? 'heading' : 'table')) continue
    if (node.type === 'table' && signature(node) !== signature(replacement)) continue
    edits.push({ start: start(node), end: end(node), text: candidate })
    expected[i] = signature(replacement)
  }

  if (!edits.length) return body
  const next = applyEdits(body, edits)
  return JSON.stringify(parse(next).map(signature)) === JSON.stringify(expected) ? next : body
}

function removeRedundantBlocks(body, eol, title) {
  if (!/<br[\s/>]/iu.test(body) && (!title || !/#|[=-]{2}/u.test(body))) return body
  const nodes = parse(body)
  const visible = nodes.filter((node) => node.type !== 'html' ||
    !/^(?:[ \t\r\n]*<br[ \t]*\/?[ \t]*>)+[ \t\r\n]*$/iu.test(node.value))
  const titleKey = (text) => text.normalize('NFC').trim().replace(/\s+/gu, ' ')
  const hasLocalAnchor = (node) => node.url?.startsWith('#') || node.children?.some(hasLocalAnchor)
  let repeated = 0
  if (title && !visible.some(hasLocalAnchor)) {
    const key = titleKey(title)
    for (const node of visible.slice(0, -1)) {
      if (node.type !== 'heading' || node.children.some(({ type }) => type !== 'text') ||
          titleKey(inlineText(node)) !== key) break
      repeated += 1
    }
  }
  const kept = visible.slice(repeated)
  if (kept.length === nodes.length) return body
  if (!kept.length) return ''

  const edits = []
  // Remove whole runs of empty editor blocks without consuming the next block's indentation.
  const lineStart = (node) => start(node) - node.position.start.column + 1
  let previous
  let removed = false
  const keep = new Set(kept)
  for (const node of nodes) {
    if (!keep.has(node)) {
      removed = true
      continue
    }
    if (removed) {
      edits.push({ start: previous ? end(previous) : 0, end: lineStart(node),
        text: previous ? eol.repeat(2) : '' })
      removed = false
    }
    previous = node
  }
  if (removed) {
    edits.push({ start: end(previous), end: body.length, text: /[\r\n]$/u.test(body) ? eol : '' })
  }
  const cleaned = applyEdits(body, edits)
  return JSON.stringify(parse(cleaned).map(signature)) === JSON.stringify(kept.map(signature)) ? cleaned : body
}

function normalizePlainProse(body) {
  if (!/(?:\S {2,}\S|\p{Script=Han}[A-Za-z]|[A-Za-z]\p{Script=Han})/u.test(body)) return body
  const nodes = parse(body)
  const expected = nodes.map(signature)
  const edits = []
  for (const [index, node] of nodes.entries()) {
    if (node.type !== 'paragraph' || node.children.length !== 1 || node.children[0].type !== 'text') continue
    const raw = body.slice(start(node), end(node))
    if (raw !== node.children[0].value || /[#@/\\=]/u.test(raw)) continue
    const text = raw
      .replace(/(\S) {2,}(?=\S)/gu, '$1 ')
      .replace(/(\p{Script=Han})(?=[A-Za-z])/gu, '$1 ')
      .replace(/([A-Za-z])(?=\p{Script=Han})/gu, '$1 ')
    if (text === raw) continue
    edits.push({ start: start(node), end: end(node), text })
    expected[index] = signature({ ...node, children: [{ ...node.children[0], value: text }] })
  }
  if (!edits.length) return body
  const cleaned = applyEdits(body, edits)
  return JSON.stringify(parse(cleaned).map(signature)) === JSON.stringify(expected) ? cleaned : body
}

function normalizeSpacing(body, eol, trimTail = true) {
  const nodes = parse(body)
  const edits = []
  const gaps = []
  function visit(node) {
    if (node.type === 'heading') {
      const raw = body.slice(start(node), end(node))
      const prefix = /^#{1,6}([ \t]{2,}|\t)(?=\S)/u.exec(raw)
      if (prefix) {
        edits.push({ start: start(node) + prefix[0].length - prefix[1].length,
          end: start(node) + prefix[0].length, text: ' ' })
      }
    }
    if (node.type === 'list' && !node.ordered) {
      for (const item of node.children) {
        const offset = start(item)
        const marker = body[offset]
        const singleLineSpacing = item.position.start.line === item.position.end.line &&
          /^[-*+]([ \t]{2,}|\t)(?=\S)/u.exec(body.slice(offset, end(item)))?.[0]
        if (singleLineSpacing) {
          edits.push({ start: offset, end: offset + singleLineSpacing.length, text: '- ' })
        } else if (marker === '*' || marker === '+') {
          edits.push({ start: offset, end: offset + 1, text: '-' })
        }
      }
    }
    for (const child of node.children ?? []) visit(child)
  }
  for (const [i, node] of nodes.entries()) {
    visit(node)
    if (!i) continue
    const previousEnd = end(nodes[i - 1])
    const gap = body.slice(previousEnd, start(node))
    // Keep indentation before the next block and only change actual block boundaries.
    const match = /^([ \t]*(?:\r\n|\r|\n)(?:[ \t]*(?:\r\n|\r|\n))*)([ \t]*)$/u.exec(gap)
    if (!match) continue
    const text = eol.repeat(2) + match[2]
    if (text !== gap) gaps.push({ start: previousEnd, end: start(node), text })
  }
  if (trimTail && nodes.length) {
    const lastEnd = end(nodes.at(-1))
    const tail = body.slice(lastEnd)
    if (/^[ \t\r\n]+$/u.test(tail) && lines(tail).length > 2) {
      gaps.push({ start: lastEnd, end: body.length, text: eol })
    }
  }

  if (!edits.length && !gaps.length) return body
  // Different bullet markers can intentionally separate lists. Keep independent gap fixes.
  const expected = JSON.stringify(nodes.map(signature))
  const next = applyEdits(body, [...edits, ...gaps])
  if (JSON.stringify(parse(next).map(signature)) === expected) return next
  if (!edits.length || !gaps.length) return body
  const spaced = applyEdits(body, gaps)
  return JSON.stringify(parse(spaced).map(signature)) === expected ? spaced : body
}

function inlineText(node) {
  if (node.type === 'text' || node.type === 'inlineCode') return node.value
  if (node.type === 'image') return node.alt ?? ''
  return (node.children ?? []).map(inlineText).join('')
}

function titleFrom(body) {
  const nodes = parse(body)
  const textNodes = nodes.filter((node) => node.type === 'heading' || node.type === 'paragraph')
  const candidates = [...textNodes.filter((node) => node.type === 'heading'),
    ...textNodes.filter((node) => node.type === 'paragraph'),
    ...nodes.filter((node) => node.type === 'list').map((node) => node.children[0]),
    ...nodes.filter((node) => node.type === 'table').map(({ children: [row] }) => ({
      type: 'text', value: row.children.slice(0, 3).map(inlineText).join('与'),
    }))]
  for (const node of candidates) {
    const line = lines(inlineText(node))[0].trim()
    const phrase = line.split(/\s*[。！？；!?;]\s*|\.\s/u)[0].trim().replace(/[：:，,。.!！?？]+$/u, '').trim()
    if (!/\p{L}/u.test(phrase) || /^(?:https?:\/\/|www\.)/iu.test(phrase)) continue
    const chars = Array.from(phrase)
    if (chars.length <= 32) return phrase
    const truncated = chars.slice(0, 32).join('')
    return (/\p{Script=Han}/u.test(truncated) ? truncated : truncated.replace(/\s+\S*$/u, '') || truncated)
      .replace(/[：:，,。.!！?？\s]+$/u, '')
  }
  return ''
}

function splitSource(source) {
  const bom = source.startsWith('\uFEFF') ? '\uFEFF' : ''
  const text = source.slice(bom.length)
  const eol = /\r\n|\r|\n/u.exec(text)?.[0] ?? '\n'
  const header = /^---[ \t]*(?:\r\n|\r|\n)[\s\S]*?^(?:---|\.\.\.)[ \t]*(?:\r\n|\r|\n|$)/mu.exec(text)
  const frontmatter = header?.index === 0 && /^[\w-]+[ \t]*:/mu.test(header[0]) ? header[0] : ''
  return { prefix: bom + frontmatter, body: text.slice(frontmatter.length), eol }
}

export function format(source, suggestTitle, managedTimeline, documentTitle = '') {
  const { prefix, body, eol } = splitSource(source)
  if (managedTimeline) return { body: prefix + normalizeSpacing(body, eol, false), title: '' }
  const repaired = normalizePlainProse(repairBlocks(body, eol))
  const title = suggestTitle ? titleFrom(repaired) : ''
  const cleaned = removeRedundantBlocks(repaired, eol, title || documentTitle)
  return { body: prefix + normalizeSpacing(cleaned, eol), title }
}
