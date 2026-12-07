import 'svelte/internal/init-operations'
import * as $ from 'svelte/internal/client'
import { flushSync, mount, unmount } from 'svelte'
import { MarBlockEditor, createBlockEditor, marDocumentFromMarkdown, marDocumentToMarkdown, registerBlockEditView, registerBlockView } from '@nimling/marblocks/svelte'
import { ancestorContentLocked, isRefOp, normalize } from '@nimling/marblocks/core'
import '@nimling/marblocks/dist/svelte/style.css'
import './marblocks.css'

const PAGE_TYPES = new Set(['doc', 'hero', 'fullpage', 'section', 'changelog', 'roadmap', 'team', 'pricing', 'glossary', 'tags', 'component', 'dbml', 'openapi', '404', 'custom', 'milestone', 'epic', 'feature', 'bug'])
const BAND_TYPES = new Set(['hero', 'fullpage', 'dbml'])
const ISSUE_TYPES = new Set(['milestone', 'epic', 'feature', 'bug'])
const CALLOUT_GLYPHS = { tip: '✦', note: 'ℹ', warning: '⚠', info: 'ℹ', check: '✓', abstract: '≡', success: '✔', question: '?', failure: '✕', danger: '⚡', bug: '✱', example: '❯', quote: '❝' }
const KEY_GLYPHS = { ctrl: 'Ctrl', control: 'Ctrl', alt: 'Alt', option: '⌥', opt: '⌥', shift: '⇧', cmd: '⌘', command: '⌘', meta: '⌘', win: '⊞', windows: '⊞', super: '⊞', enter: '↵', return: '↵', tab: '⇥', esc: 'Esc', escape: 'Esc', space: 'Space', backspace: '⌫', delete: 'Del', del: 'Del', up: '↑', down: '↓', left: '←', right: '→', home: 'Home', end: 'End', pgup: 'PgUp', pgdn: 'PgDn', plus: '+', minus: '−' }
const SYNTAX = /(\[\^[^\]\s]+\]|\+\+[a-z0-9+\- ]+\+\+|\$[^$\s](?:[^$\n]*[^$\s])?\$(?!\d)|~[^~\s]+~|\^\^|\^[^^\s]+\^|==)/i
const FENCE = /^ {0,3}(`{3,}|~{3,})/
const FOOTNOTE = /^\[\^([^\]\s]+)\]:[ \t]*(.*)$/
const ABBR = /^\*\[([^\]\n]+)\]:[ \t]*(.+?)[ \t]*$/
const LINK_TITLE = /\[[^\]]*\]\(([^)\s]+)\s+"([^"]*)"\)/g
const DT = '\uE001'
const DD = '\uE002'
const FRONT = /^\uFEFF?---\r?\n(?:[^\n]*\n)*?(?:---|\.\.\.)\r?(?:\n|$)/
const ABBR_DEF = /^\*\[[^\]\n]+\]:/m
const MARKER = /^[ \t]*\d+[.)][ \t]/gm
const DEFINITION = /^[^\s:>#|*+-][^\n]*\n:[ \t]+\S/m
const SLASH = new Set(['Text', 'Heading 1', 'Heading 2', 'Heading 3', 'Heading 4', 'Bulleted list', 'Numbered list', 'Task list', 'Quote', 'Code block', 'Mermaid diagram', 'Divider', 'Table', 'Toggle', 'Callout'])
const KEYS = new Set(['Enter', 'ArrowUp', 'ArrowDown', 'Escape'])
const POST_DELAY = 400
const GROUP_LIMIT = 200
const NOTICE = 'Read only here: this file holds markdown the preview cannot write back unchanged. Edit it in the code editor.'

const empty = { meta: [], body: '', notes: [], refs: [], titles: {}, terms: null, front: '', editable: false, note: '' }
let page = empty

const kids = (value) => [value].flat(Infinity).filter((item) => item != null && item !== false).map((item) => (item instanceof Node ? item : document.createTextNode(String(item))))

const fill = (parent, value) => parent.replaceChildren(...kids(value))

const h = (tag, props, children) => {
  if (props instanceof Node || Array.isArray(props) || typeof props !== 'object' || props === null) {
    children = props
    props = {}
  }
  const el = document.createElement(tag)
  for (const [key, value] of Object.entries(props)) {
    if (value == null || value === false) continue
    if (key.startsWith('on')) el.addEventListener(key.slice(2).toLowerCase(), value)
    else if (key === 'class') el.className = [value].flat().filter(Boolean).join(' ')
    else if (key === 'innerHTML') el.innerHTML = value
    else if (key === 'style' && typeof value === 'object') for (const [name, entry] of Object.entries(value)) name.startsWith('--') ? el.style.setProperty(name, String(entry)) : (el.style[name] = entry)
    else el.setAttribute(key, value === true ? '' : String(value))
  }
  el.append(...kids(children))
  return el
}

const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
const sentence = (word) => word.charAt(0).toUpperCase() + word.slice(1)
const slug = (text) => text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '-').replace(/^-|-$/g, '')
const object = (value) => (value && typeof value === 'object' && !Array.isArray(value) ? value : {})
const list = (value) => (Array.isArray(value) ? value : typeof value === 'string' ? value.split(',').map((item) => item.trim()).filter(Boolean) : [])
const hide = (event) => {
  event.target.style.display = 'none'
}

const prepare = (text) => {
  const meta = marDocumentFromMarkdown(text).frontmatter
  const front = meta.length ? FRONT.exec(text)?.[0] ?? '' : ''
  const lines = text.slice(front.length).replace(/^\uFEFF/, '').replace(/\r\n/g, '\n').split('\n')
  const out = []
  const defs = {}
  const abbrs = {}
  const titles = {}
  const refs = []
  let fence = null
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i]
    if (fence) {
      out.push(line)
      if (new RegExp('^ {0,3}' + fence[0] + '{' + fence.length + ',}\\s*$').test(line)) fence = null
      continue
    }
    const open = FENCE.exec(line)
    if (open) {
      fence = open[1]
      out.push(line)
      continue
    }
    const note = FOOTNOTE.exec(line)
    if (note) {
      const parts = [note[2]]
      while (i + 1 < lines.length && /^( {4}|\t)/.test(lines[i + 1])) parts.push(lines[++i].trim())
      defs[note[1]] = parts.filter(Boolean).join(' ')
      continue
    }
    const abbr = ABBR.exec(line)
    if (abbr) {
      abbrs[abbr[1].trim()] = abbr[2]
      continue
    }
    if (line.trim() && !/^\s*([-*+>#|:]|\d+\.\s)/.test(line) && /^:[ \t]+\S/.test(lines[i + 1] ?? '')) {
      out.push(DT + line.trim(), '')
      while (/^:[ \t]+\S/.test(lines[i + 1] ?? '')) out.push(DD + lines[++i].replace(/^:[ \t]+/, ''), '')
      continue
    }
    for (const match of line.matchAll(LINK_TITLE)) titles[match[1]] = match[2]
    for (const match of line.matchAll(/\[\^([^\]\s]+)\](?!:)/g)) if (!refs.includes(match[1])) refs.push(match[1])
    out.push(line)
  }
  const names = Object.keys(abbrs).sort((a, b) => b.length - a.length)
  return {
    meta,
    front,
    editable: false,
    note: NOTICE,
    body: out.join('\n'),
    refs,
    notes: refs.filter((label) => label in defs).map((label) => ({ label, text: defs[label] })),
    titles,
    terms: names.length ? { map: abbrs, pattern: new RegExp('(^|[^\\p{L}\\p{N}_])(' + names.map(escapeRegExp).join('|') + ')(?![\\p{L}\\p{N}_])', 'u') } : null,
  }
}

const textOf = (content) => (Array.isArray(content) ? content.map((op) => (typeof op.insert === 'string' ? op.insert : '')).join('') : '')

const wrapMarks = (node, marks, title) => {
  if (marks.code) node = h('code', node)
  if (marks.strike) node = h('s', node)
  if (marks.italic) node = h('em', node)
  if (marks.bold) node = h('strong', node)
  if (marks.link) node = h('a', { href: marks.link.href, title, target: marks.link.target, rel: marks.link.rel }, node)
  return node
}

const imageSource = (raw) => {
  const theme = /#only-(light|dark)$/.exec(raw)
  return { src: theme ? raw.slice(0, -theme[0].length) : raw, light: theme?.[1] === 'light' }
}

const abbreviate = (text, used) => {
  const terms = page.terms
  if (!terms) return [text]
  const nodes = []
  let rest = text
  for (let match = terms.pattern.exec(rest); match; match = terms.pattern.exec(rest)) {
    const term = match[2]
    const at = match.index + match[1].length
    if (used.has(term)) {
      nodes.push(rest.slice(0, at + term.length))
    } else {
      used.add(term)
      nodes.push(rest.slice(0, at), h('abbr', { class: 'np-abbr', title: terms.map[term] }, term))
    }
    rest = rest.slice(at + term.length)
  }
  if (rest) nodes.push(rest)
  return nodes
}

const keysNode = (body) =>
  h('span', { class: 'np-keys' }, body.split('+').map((name) => name.trim()).filter(Boolean).flatMap((name, index) => {
    const key = name.toLowerCase()
    const label = KEY_GLYPHS[key] ?? (key.length === 1 ? key.toUpperCase() : sentence(key))
    return [index ? h('span', { class: 'np-key-join' }, '+') : null, h('kbd', { class: 'np-key' }, label)]
  }))

const pieceNode = (piece, used) => {
  const { text } = piece
  if (piece.kind === 'note') {
    const number = page.refs.indexOf(piece.label) + 1
    const note = page.notes.find((item) => item.label === piece.label)
    return note ? h('sup', { class: 'np-footnote-ref', title: note.text.replace(/[`*_[\]]/g, '') }, h('a', { href: '#fn-' + piece.label }, String(number))) : text
  }
  if (piece.kind === 'keys') return keysNode(text.slice(2, -2))
  if (piece.kind === 'math') return h('span', { class: 'np-math' }, text.slice(1, -1))
  if (piece.kind === 'sub') return h('sub', text.slice(1, -1))
  if (piece.kind === 'sup') return h('sup', text.slice(1, -1))
  const marks = piece.marks ?? {}
  const nodes = marks.code || marks.link ? [text] : abbreviate(text, used)
  return wrapMarks(nodes, marks, marks.link ? page.titles[marks.link.href] : undefined)
}

const refNode = (piece) => {
  const { ref, attrs } = piece
  const options = object(ref.attrs)
  if (ref.insert.ref === 'break') return h('br')
  if (ref.insert.ref === 'image') {
    const { src, light } = imageSource(String(options.src ?? ''))
    const align = /align=(left|right)/.exec(attrs ?? '')?.[1]
    if (light) return null
    const img = h('img', { class: ['np-inline-image', align ? 'np-image-' + align : '', /\.zoom\b/.test(attrs ?? '') ? 'zoom' : ''], src, alt: String(options.alt ?? ''), onError: hide })
    return options.href ? h('a', { href: String(options.href) }, img) : img
  }
  return h('span', { class: 'np-mention' }, String(options.label ?? ''))
}

const pairs = (pieces) => {
  const open = {}
  for (const piece of pieces) {
    if (piece.kind !== 'mark') continue
    const held = open[piece.text]
    if (held && piece.close) {
      held.pair = piece
      held.opener = true
      piece.pair = held
      delete open[piece.text]
    } else if (piece.open) {
      open[piece.text] = piece
    }
  }
}

const inline = (content) => {
  const pieces = []
  for (const op of content) {
    if (isRefOp(op)) {
      pieces.push({ kind: 'ref', ref: op, attrs: '' })
      continue
    }
    let text = op.insert
    const last = pieces[pieces.length - 1]
    if (last?.kind === 'ref' && last.ref.insert.ref === 'image') {
      const attrs = /^\{([^}]*)\}/.exec(text)
      if (attrs) {
        last.attrs = attrs[1]
        text = text.slice(attrs[0].length)
      }
    }
    if (op.marks?.code) {
      pieces.push({ kind: 'text', text, marks: op.marks })
      continue
    }
    const parts = text.split(SYNTAX)
    parts.forEach((part, index) => {
      if (!part) return
      if (index % 2 === 0) {
        pieces.push({ kind: 'text', text: part, marks: op.marks })
        return
      }
      if (part === '==' || part === '^^') {
        pieces.push({ kind: 'mark', text: part, open: !/^\s/.test(parts[index + 1] ?? ''), close: !/\s$/.test(parts[index - 1] ?? '') })
        return
      }
      const kind = part.startsWith('[^') ? 'note' : part.startsWith('++') ? 'keys' : part.startsWith('$') ? 'math' : part.startsWith('~') ? 'sub' : 'sup'
      pieces.push({ kind, text: part, label: kind === 'note' ? part.slice(2, -1) : '', marks: op.marks })
    })
  }
  pairs(pieces)
  const used = new Set()
  const frames = [{ node: null, kids: [] }]
  for (const piece of pieces) {
    const top = frames[frames.length - 1]
    if (piece.kind === 'mark') {
      if (!piece.pair) {
        top.kids.push(piece.text)
      } else if (piece.opener) {
        frames.push({ node: piece, kids: [] })
      } else {
        const at = frames.findIndex((frame) => frame.node === piece.pair)
        if (at < 0) continue
        while (frames.length - 1 > at) {
          const inner = frames.pop()
          frames[frames.length - 1].kids.push(...inner.kids)
        }
        const frame = frames.pop()
        frames[frames.length - 1].kids.push(h(piece.text === '==' ? 'mark' : 'ins', frame.kids))
      }
      continue
    }
    top.kids.push(piece.kind === 'ref' ? refNode(piece) : pieceNode(piece, used))
  }
  while (frames.length > 1) {
    const frame = frames.pop()
    frames[frames.length - 1].kids.push(frame.node.text, ...frame.kids)
  }
  return frames[0].kids
}

const inlineMarkdown = (text) => {
  const doc = marDocumentFromMarkdown(text)
  const block = doc.blocks[doc.root[0]]
  return block && Array.isArray(block.content) ? inline(block.content) : [text]
}

const cardOf = (content) => {
  const link = content[0]?.marks?.link
  const tail = textOf(content.slice(1))
  const attrs = link && /^\s*\{([^}]*)\}\s*$/.exec(tail)
  if (!attrs || !/\.np-card\b/.test(attrs[1])) return null
  const icon = /icon=(\S+)/.exec(attrs[1])?.[1]
  return h('a', { class: 'np-card', href: link.href }, [icon ? h('span', { class: 'np-card-icon' }, icon) : null, h('span', { class: 'np-card-title' }, textOf(content.slice(0, 1)))])
}
const paragraph = (el, content) => {
  if (!content.length) return
  const text = textOf(content)
  const card = cardOf(content)
  if (card) {
    el.className = 'np-card-wrap'
    fill(el, card)
    return
  }
  const math = /^\$\$([\s\S]+)\$\$$/.exec(text.trim())
  if (math) {
    el.className = 'np-math np-math-display'
    el.textContent = math[1].trim()
    return
  }
  const lead = text.charAt(0)
  if (lead === DT || lead === DD) {
    const [first, ...rest] = content
    el.classList.add(lead === DT ? 'np-dt' : 'np-dd')
    fill(el, inline(typeof first.insert === 'string' ? [{ ...first, insert: first.insert.slice(1) }, ...rest] : content))
    return
  }
  fill(el, inline(content))
}

const decorate = (root, doc) => {
  for (const el of root.querySelectorAll('.mar-be-text[data-block-id]')) {
    const block = doc.blocks[el.getAttribute('data-block-id')]
    if (!block || !Array.isArray(block.content)) continue
    if (block.kind === 'heading') {
      el.id = block.options.anchor || slug(textOf(block.content))
      fill(el, inline(block.content))
    } else if (block.kind === 'paragraph') {
      paragraph(el, block.content)
    }
  }
}

const component = (html, init, update) => {
  const template = $.from_html(html)
  return ($$anchor, $$props) => {
    $.push($$props, true)
    const root = template()
    init(root, $$props)
    $.template_effect(() => update(root, $$props))
    $.append($$anchor, root)
    $.pop()
  }
}

const codeBar = (root, code, language, title) => {
  const label = language && language !== 'plaintext' ? language : 'text'
  const [name, tools] = root.firstChild.children
  name.className = title ? 'np-code-title' : 'np-code-lang'
  name.textContent = title || label
  if (tools) {
    tools.firstChild.textContent = label
    tools.firstChild.style.display = title ? '' : 'none'
  }
}

const CodeRead = component(
  '<div class="np-code"><div class="np-code-bar"><span></span><div class="np-code-tools"><span class="np-code-lang-tag"></span><button class="np-code-copy" type="button">Copy</button></div></div><pre><code></code></pre></div>',
  (root, props) => {
    const copy = root.querySelector('button')
    copy.addEventListener('click', () => {
      navigator.clipboard?.writeText(textOf(props.block.content))
      copy.textContent = 'Copied'
      setTimeout(() => (copy.textContent = 'Copy'), 1200)
    })
  },
  (root, props) => {
    const code = textOf(props.block.content)
    const language = String(props.block.options.language ?? '')
    codeBar(root, code, language, String(props.block.options.title ?? ''))
    const el = root.querySelector('code')
    el.className = 'language-' + language
    el.textContent = code
  },
)

const CodeEdit = component(
  '<div class="np-code"><div class="np-code-bar"><span></span></div><textarea class="np-code-input" spellcheck="false" wrap="off"></textarea></div>',
  (root, props) => root.querySelector('textarea').addEventListener('input', (event) => props.setText(event.target.value)),
  (root, props) => {
    const area = root.querySelector('textarea')
    const code = props.node.textContent
    codeBar(root, code, String(props.node.options.language ?? ''), String(props.node.options.title ?? ''))
    if (area.value !== code) area.value = code
    area.rows = code.split('\n').length
    area.readOnly = props.node.edit === 'lockContent' || props.node.edit === 'locked' || ancestorContentLocked(props.engine.doc.value, props.node.id)
  },
)

const ordered = (node) =>
  component(
    '<ol><!></ol>',
    (root, props) => {
      const slot = $.child(root)
      $.snippet(slot, () => props.children ?? $.noop)
      $.reset(root)
    },
    (root, props) => {
      const block = node(props)
      const start = block.options.start
      root.setAttribute('data-block-id', block.id)
      root.className = props.class ?? 'mar-block-edit-block'
      if (Number.isInteger(start) && start !== 1) root.setAttribute('start', start)
      else root.removeAttribute('start')
    },
  )

registerBlockView({ type: 'codeBlock', component: CodeRead })
registerBlockView({ type: 'orderedList', component: ordered((props) => props.block) })
registerBlockEditView({ type: 'orderedList', component: ordered((props) => ({ id: props.node.id, options: props.node.options })) })
registerBlockEditView({ type: 'codeBlock', component: CodeEdit })

const scalar = (value) => value === null || typeof value !== 'object'

const metaValue = (value) => {
  if (Array.isArray(value) && value.every(scalar)) return h('span', { class: 'np-meta-tags' }, value.map((item) => h('span', { class: 'np-tag' }, String(item))))
  if (scalar(value)) return h('span', String(value))
  return metaList(Array.isArray(value) ? value.map((item, index) => ({ key: String(index + 1), value: item })) : Object.entries(value).map(([key, item]) => ({ key, value: item })))
}

const metaList = (entries) =>
  h('dl', { class: 'np-meta' }, entries.flatMap((entry) => [h('dt', entry.key), h('dd', metaValue(entry.value))]))

const actionLink = (action) => h('a', { class: 'np-action np-action-' + (action.variant ?? 'primary'), href: action.link }, action.text)

const band = (fm, data) => {
  const align = ['start', 'end', 'center'].includes(data.align) ? data.align : 'start'
  const image = typeof data.image === 'string' ? data.image : ''
  const banner = typeof (data.banner ?? data.background ?? fm.background) === 'string' ? data.banner ?? data.background ?? fm.background : ''
  const tagline = data.tagline ?? data.subtitle ?? fm.description
  return h('section', { class: ['np-hero', 'np-hero-align-' + align, image ? 'np-hero-side' : ''] }, [
    banner ? h('div', { class: 'np-hero-banner', style: { backgroundImage: 'url("' + banner + '")' } }) : null,
    h('div', { class: 'np-hero-inner' }, [
      h('div', { class: 'np-hero-copy' }, [
        typeof data.logo === 'string' ? h('img', { class: 'np-hero-logo', src: data.logo, alt: '', onError: hide }) : null,
        data.eyebrow ? h('p', { class: 'np-hero-eyebrow' }, String(data.eyebrow)) : null,
        h('h1', { class: 'np-hero-title' }, String(fm.title)),
        tagline ? h('p', { class: 'np-hero-tagline' }, String(tagline)) : null,
        data.lead ? h('p', { class: 'np-hero-lead' }, String(data.lead)) : null,
      ]),
      image ? h('div', { class: 'np-hero-art' }, h('img', { src: image, alt: '', onError: hide })) : null,
    ]),
  ])
}

const head = (fm, data) => {
  if (ISSUE_TYPES.has(fm.type)) {
    return h('header', { class: 'np-head np-issue-head' }, [
      h('span', { class: ['np-chip', 'np-issue-kind-' + fm.type] }, fm.type),
      data.date ? h('span', { class: 'np-issue-date' }, String(data.date).slice(0, 10)) : null,
      h('h1', { class: 'np-title' }, String(fm.title)),
      fm.description ? h('p', { class: 'np-description' }, String(fm.description)) : null,
    ])
  }
  if (fm.type === 'changelog') {
    return h('header', { class: 'np-head np-changelog-head' }, [
      data.version ? h('span', { class: 'np-chip' }, 'v' + data.version) : null,
      data.release_date ? h('span', { class: 'np-issue-date' }, String(data.release_date).slice(0, 10)) : null,
      h('h1', { class: 'np-title' }, String(data.title ?? fm.title)),
      data.description ? h('p', { class: 'np-description' }, String(data.description)) : null,
    ])
  }
  return h('header', { class: 'np-head' }, [h('h1', { class: 'np-title' }, String(fm.title)), fm.description ? h('p', { class: 'np-description' }, String(fm.description)) : null])
}

const team = (data) => {
  const members = Array.isArray(data.members) ? data.members.map(object) : []
  return h('div', { class: ['np-team-grid', 'np-team-align-' + (data.align === 'center' ? 'center' : 'start')], style: data.columns ? { gridTemplateColumns: 'repeat(' + data.columns + ', minmax(0, 1fr))' } : undefined }, members.map((member) =>
    h('article', { class: 'np-team-member' }, [
      member.image ? h('img', { class: 'np-team-image', src: member.image, alt: member.name, onError: hide }) : h('div', { class: 'np-team-monogram' }, String(member.name ?? '').split(/\s+/).filter(Boolean).slice(0, 2).map((part) => part.charAt(0).toUpperCase()).join('')),
      h('h2', { class: 'np-team-name' }, String(member.name ?? '')),
      member.role ? h('p', { class: 'np-team-role' }, String(member.role)) : null,
      member.bio ? h('p', { class: 'np-team-bio' }, inlineMarkdown(String(member.bio))) : null,
      Array.isArray(member.links) && member.links.length ? h('div', { class: 'np-team-links' }, member.links.map((link) => h('a', { class: 'np-team-link', href: link.link }, link.text))) : null,
    ])))
}

const pricing = (data) => {
  const tiers = Array.isArray(data.tiers) ? data.tiers.map(object) : []
  return [
    h('div', { class: 'np-pricing-grid', style: { '--np-pricing-columns': typeof data.columns === 'number' ? data.columns : Math.min(tiers.length, 4) } }, tiers.map((tier) =>
      h('article', { class: ['np-pricing-tier', tier.highlight ? 'np-pricing-tier-highlight' : ''] }, [
        h('h2', { class: 'np-pricing-name' }, String(tier.name ?? '')),
        tier.price ? h('p', { class: 'np-pricing-price' }, [h('span', String(tier.price)), tier.period ? h('span', { class: 'np-pricing-period' }, String(tier.period)) : null]) : null,
        tier.description ? h('p', { class: 'np-pricing-description' }, String(tier.description)) : null,
        Array.isArray(tier.benefits) ? h('ul', { class: 'np-pricing-benefits' }, tier.benefits.map((benefit) => h('li', { class: 'np-pricing-benefit' }, [h('span', { class: 'np-pricing-check', 'aria-hidden': 'true' }, '✓'), h('span', inlineMarkdown(String(benefit)))]))) : null,
        tier.action ? actionLink({ ...object(tier.action), variant: object(tier.action).variant ?? 'primary' }) : null,
      ]))),
    data.footnote ? h('p', { class: 'np-pricing-footnote' }, inlineMarkdown(String(data.footnote))) : null,
  ]
}

const top = (meta) => {
  if (!meta.length) return null
  const fm = Object.fromEntries(meta.map((entry) => [entry.key, entry.value]))
  const known = fm.type === undefined ? 'title' in fm : PAGE_TYPES.has(String(fm.type))
  if (!known || !('title' in fm)) return metaList(meta)
  const data = object(fm.data)
  return [BAND_TYPES.has(fm.type) ? band(fm, data) : head(fm, data), fm.type === 'team' ? team(data) : null, fm.type === 'pricing' ? pricing(data) : null]
}

const tail = (meta) => {
  const fm = Object.fromEntries(meta.map((entry) => [entry.key, entry.value]))
  const known = fm.type === undefined ? 'title' in fm : PAGE_TYPES.has(String(fm.type))
  if (!known || !('title' in fm)) return null
  const tags = list(fm.tags)
  return [
    tags.length ? h('div', { class: 'np-tags' }, tags.map((tag) => h('span', { class: 'np-tag' }, tag))) : null,
    typeof fm.footer === 'string' ? h('p', { class: 'np-page-footer' }, fm.footer) : null,
  ]
}

const notes = (items) =>
  items.length
    ? h('section', { class: 'np-footnotes' }, [h('ol', items.map((item) => h('li', { id: 'fn-' + item.label }, inlineMarkdown(item.text))))])
    : null

const sigOf = (doc, id) => marDocumentToMarkdown({ ...doc, root: [id], frontmatter: [] }).trim()

const rootsOf = (doc) => doc.root.map((id) => ({ id, sig: sigOf(doc, id), start: Number.isInteger(doc.blocks[id].options.start) ? doc.blocks[id].options.start : 1 })).filter((root) => root.sig)

const wordsOf = (text) => text.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? []

const lossy = (unit) => {
  if (ABBR_DEF.test(unit.text) || DEFINITION.test(unit.text)) return true
  const bare = (text) => (unit.start !== 1 ? text.replace(MARKER, '') : text)
  const kept = new Set(wordsOf(bare(unit.sigs.join('\n'))))
  return wordsOf(bare(unit.text)).some((word) => !kept.has(word))
}

const chunksOf = (core) => {
  const chunks = []
  const colons = []
  let body = []
  let gap = []
  let fence = null
  const track = (line) => {
    if (fence) {
      if (fence.test(line)) fence = null
      return
    }
    const ticks = FENCE.exec(line)
    if (ticks) {
      fence = new RegExp('^ {0,3}' + ticks[1][0] + '{' + ticks[1].length + ',}\\s*$')
      return
    }
    const colon = /^(:{3,})[ \t]*(\S.*)?$/.exec(line)
    if (!colon) return
    if (colon[2]) colons.push(colon[1].length)
    else if (colons.length && colon[1].length >= colons[colons.length - 1]) colons.pop()
  }
  for (const line of core.split('\n')) {
    const inside = fence || colons.length
    if (!inside && !line.trim()) {
      if (body.length) gap.push(line)
      continue
    }
    if (!inside && gap.length) {
      chunks.push({ text: body.join('\n'), sep: '\n' + gap.map((blank) => blank + '\n').join('') })
      body = []
      gap = []
    }
    body.push(line)
    track(line)
  }
  if (body.length) chunks.push({ text: body.join('\n'), sep: '' })
  return chunks
}

const mapSource = (rest) => {
  if (marDocumentFromMarkdown(rest).frontmatter.length) return null
  const lead = /^\uFEFF?(?:[ \t]*\r?\n)*/.exec(rest)[0]
  const trimmed = rest.slice(lead.length).trimEnd()
  const core = trimmed.replace(/\r\n/g, '\n')
  const roots = rootsOf(normalize(marDocumentFromMarkdown(core)))
  const chunks = chunksOf(core)
  const units = []
  let at = 0
  for (let i = 0; i < chunks.length; ) {
    let unit = null
    for (let j = i; j < Math.min(chunks.length, i + GROUP_LIMIT) && !unit; j += 1) {
      const text = chunks.slice(i, j + 1).map((chunk, x) => (x < j - i ? chunk.text + chunk.sep : chunk.text)).join('')
      const sigs = rootsOf(normalize(marDocumentFromMarkdown(text))).map((root) => root.sig)
      if (sigs.length && sigs.every((sig, x) => sig === roots[at + x]?.sig)) unit = { text, sep: chunks[j].sep, from: at, sigs, start: 1, next: j + 1 }
    }
    if (!unit) return null
    units.push(unit)
    at += unit.sigs.length
    i = unit.next
  }
  if (at !== roots.length) return null
  const doc = normalize(marDocumentFromMarkdown(core))
  doc.blocks = { ...doc.blocks }
  const ids = rootsOf(doc).map((root) => root.id)
  for (const unit of units) {
    const lists = unit.sigs.map((_, x) => doc.blocks[ids[unit.from + x]]).filter((block) => block.kind === 'orderedList')
    const first = lists.length === 1 ? /^(\d+)[.)][ \t]/m.exec(unit.text.replace(/^(`{3,}|~{3,})[\s\S]*?^\1/gm, '')) : null
    unit.start = first ? Number(first[1]) : 1
    if (unit.start !== 1) doc.blocks[lists[0].id] = { ...lists[0], options: { ...lists[0].options, start: unit.start } }
    if (!lossy(unit)) continue
    for (let x = 0; x < unit.sigs.length; x += 1) doc.blocks[ids[unit.from + x]] = { ...doc.blocks[ids[unit.from + x]], edit: 'lockContent' }
  }
  const owner = units.flatMap((unit, index) => unit.sigs.map(() => index))
  return { doc, units, owner, sigs: roots.map((root) => root.sig), lead, trail: rest.slice(lead.length + trimmed.length), eol: rest.includes('\r\n') ? '\r\n' : '\n', front: '' }
}

const align = (before, after) => {
  const table = Array.from({ length: before.length + 1 }, () => new Uint32Array(after.length + 1))
  for (let i = before.length - 1; i >= 0; i -= 1) {
    for (let j = after.length - 1; j >= 0; j -= 1) table[i][j] = before[i] === after[j] ? table[i + 1][j + 1] + 1 : Math.max(table[i + 1][j], table[i][j + 1])
  }
  const into = new Array(after.length).fill(-1)
  for (let i = 0, j = 0; i < before.length && j < after.length; ) {
    if (before[i] === after[j]) {
      into[j] = i
      i += 1
      j += 1
    } else if (table[i + 1][j] >= table[i][j + 1]) {
      i += 1
    } else {
      j += 1
    }
  }
  return into
}

const compose = (source, doc) => {
  const roots = rootsOf(doc)
  const into = align(source.sigs, roots.map((root) => root.sig))
  const placed = new Map()
  into.forEach((old, index) => {
    if (old >= 0) placed.set(old, index)
  })
  const intact = source.units.map((unit) => unit.sigs.every((_, x) => placed.has(unit.from + x) && placed.get(unit.from + x) === placed.get(unit.from) + x))
  const parts = []
  roots.forEach((root, index) => {
    const old = into[index]
    const unit = old >= 0 && intact[source.owner[old]] ? source.units[source.owner[old]] : null
    if (!unit) parts.push({ text: root.start !== 1 ? root.sig.replace(/^(\d+)\. /gm, (_, n) => Number(n) + root.start - 1 + '. ') : root.sig, sep: '' })
    else if (old === unit.from) parts.push({ text: unit.text, sep: unit.sep })
  })
  const core = parts.map((part, index) => part.text + (index < parts.length - 1 ? part.sep || '\n\n' : '')).join('')
  return source.front + source.lead + core.replace(/\n/g, source.eol) + (core && !source.trail && !source.sigs.length ? '\n' : source.trail)
}


let source = null
let shown = null
let pending = []
let timer = 0
let app = null
const open = new Map()

const flush = () => {
  if (!source) return
  const text = compose(source, engine.doc.value)
  if (text === shown) return
  shown = text
  pending = [...pending, text].slice(-16)
  window.webkit?.messageHandlers?.editor?.postMessage({ markdown: text })
}

const schedule = () => {
  clearTimeout(timer)
  timer = setTimeout(flush, POST_DELAY)
}

const closeOverlay = (id) => {
  const held = open.get(id)
  if (!held) return
  held.stop?.()
  held.el.remove()
  open.delete(id)
}

const rectOf = (anchor) => {
  const value = typeof anchor === 'function' ? anchor() : anchor
  return value instanceof Element ? value.getBoundingClientRect() : value
}

const place = (el, rect) => {
  const below = window.innerHeight - rect.bottom
  const flip = below < 192 && rect.top > below
  el.style.top = flip ? '' : rect.bottom + 4 + 'px'
  el.style.bottom = flip ? window.innerHeight - rect.top + 4 + 'px' : ''
  el.style.maxHeight = (flip ? rect.top : below) - 12 + 'px'
  el.style.left = 'max(0.5rem, min(' + rect.left + 'px, calc(100vw - 20.5rem)))'
}

const row = (title, note, active, onClick) =>
  h('button', { type: 'button', class: ['np-menu-row', active ? 'np-menu-active' : ''], onMousedown: (event) => event.preventDefault(), onClick }, [h('span', { class: 'np-menu-title' }, title), note ? h('span', { class: 'np-menu-note' }, note) : null])

const slashMenu = (overlay) => {
  const el = h('div', { class: 'np-menu', role: 'listbox' })
  const draw = () => {
    const { state } = overlay.props
    const rect = rectOf(overlay.anchor)
    el.hidden = !rect || state.loading || !state.items.length
    if (el.hidden) return
    place(el, rect)
    fill(el, state.items.map((item, index) => {
      const entry = row(item.title, item.description, index === state.selectedIndex, () => overlay.on.select(index))
      entry.addEventListener('mouseenter', () => overlay.on['update:selectedIndex'](index))
      return entry
    }))
  }
  open.set(overlay.id, { el, overlay, stop: overlay.props.subscribe(draw) })
  menuEl.append(el)
  draw()
}

const blockMenu = (overlay) => {
  const el = h('div', { class: 'np-menu' })
  const backdrop = h('div', { class: 'np-menu-backdrop' })
  const host = h('div', { class: 'np-overlay' }, [backdrop, el])
  const done = () => {
    overlay.on.close?.()
    closeOverlay(overlay.id)
  }
  backdrop.addEventListener('mousedown', done)
  const rect = rectOf(overlay.anchor)
  const options = overlay.props.options.filter((option) => !option.shared)
  if (!rect || !options.length) return
  let expanded = -1
  const draw = () => {
    place(el, rect)
    fill(el, options.flatMap((option, index) => {
      const entry = row(option.title, option.description, expanded === index, () => {
        if (option.choices || option.input) {
          expanded = expanded === index ? -1 : index
          draw()
          return
        }
        option.run?.(rect)
        done()
      })
      if (expanded !== index) return [entry]
      if (option.choices) return [entry, h('div', { class: 'np-menu-sub' }, option.choices.map((choice) => row(choice.title, choice.description, choice.active, () => { choice.run(); done() })))]
      const input = h('input', { class: 'np-menu-input', value: option.input.value ?? '', placeholder: option.input.placeholder ?? '' })
      input.value = option.input.value ?? ''
      input.addEventListener('keydown', (event) => {
        if (event.key !== 'Enter') return
        option.input.apply(input.value)
        done()
      })
      queueMicrotask(() => input.focus())
      return [entry, h('div', { class: 'np-menu-sub' }, input)]
    }))
  }
  open.set(overlay.id, { el: host, overlay })
  menuEl.append(host)
  draw()
}

const openOverlay = (overlay) => {
  closeOverlay(overlay.id)
  if (overlay.type === 'slashMenu') slashMenu(overlay)
  else if (overlay.type === 'blockMenu') blockMenu(overlay)
}

const engine = createBlockEditor({
  contentType: 'markdown',
  onUpdate: schedule,
  onOpenOverlay: openOverlay,
  onCloseOverlay: closeOverlay,
})
engine.config.slashCommands = engine.config.slashCommands.filter((command) => SLASH.has(command.title))
engine.setEditable(false)

const topEl = h('div')
const noteEl = h('p', { class: 'np-readonly' })
const editorEl = h('div', { class: 'np-editor' })
const bottomEl = h('div')
const menuEl = h('div', { class: 'np-overlays' })
const docEl = h('div', { class: 'np-doc' }, [topEl, noteEl, editorEl, bottomEl, menuEl])
docEl.addEventListener('keydown', (event) => {
  const menu = [...open.values()].find((held) => held.overlay.type === 'slashMenu')
  if (menu && !menu.overlay.props.state.items.length && KEYS.has(event.key)) event.stopPropagation()
}, true)
document.getElementById('app').append(docEl)

const paint = () => {
  fill(topEl, top(page.meta))
  noteEl.textContent = page.note
  noteEl.hidden = !page.note
  fill(bottomEl, [page.editable ? null : notes(page.notes), tail(page.meta)])
  if (app) unmount(app)
  app = mount(MarBlockEditor, { target: editorEl, props: { engine, mode: page.editable ? 'edit' : 'read' } })
  flushSync()
  if (!page.editable) decorate(editorEl, engine.doc.value)
}

window.marblocks = (value) => {
  const echo = pending.lastIndexOf(value)
  if (value === shown || echo >= 0) {
    pending = pending.slice(echo + 1)
    return
  }
  clearTimeout(timer)
  pending = []
  shown = value
  page = prepare(value)
  source = mapSource(value.slice(page.front.length))
  page.editable = source !== null
  if (source) {
    page.note = ''
    source.front = page.front
    engine.setContent(source.doc)
  } else {
    engine.setContent(page.body)
  }
  engine.setEditable(page.editable)
  paint()
}
