import { createApp, defineComponent, h, ref, shallowRef } from 'vue'
import { MarBlockReader, NodeViewContent, isRefOp, marDocumentFromMarkdown, registerBlockView } from '@nimling/marblocks'
import '@nimling/marblocks/dist/style.css'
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
const VIEW = ['node', 'selected', 'editable', 'engine', 'editor', 'extension', 'getPos', 'setText', 'updateAttributes', 'deleteNode', 'contenteditable']

const empty = { meta: [], body: '', notes: [], refs: [], titles: {}, terms: null }
const page = shallowRef(empty)

const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
const sentence = (word) => word.charAt(0).toUpperCase() + word.slice(1)
const slug = (text) => text.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '-').replace(/^-|-$/g, '')
const object = (value) => (value && typeof value === 'object' && !Array.isArray(value) ? value : {})
const list = (value) => (Array.isArray(value) ? value : typeof value === 'string' ? value.split(',').map((item) => item.trim()).filter(Boolean) : [])
const hide = (event) => {
  event.target.style.display = 'none'
}

const split = (text) => {
  const lines = text.replace(/^\uFEFF/, '').replace(/\r\n/g, '\n').split('\n')
  const end = lines.findIndex((line, index) => index > 0 && (line === '---' || line === '...'))
  return lines[0] === '---' && end > 0 ? lines.slice(end + 1) : lines
}

const prepare = (text) => {
  const meta = marDocumentFromMarkdown(text).frontmatter
  const lines = meta.length ? split(text) : text.replace(/\r\n/g, '\n').split('\n')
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
  const titled = /^(\S+)\s+(?:"([^"]*)"|'([^']*)')$/.exec(raw)
  const src = titled ? titled[1] : raw
  const theme = /#only-(light|dark)$/.exec(src)
  return { src: theme ? src.slice(0, -theme[0].length) : src, caption: titled ? (titled[2] ?? titled[3]) : '', light: theme?.[1] === 'light' }
}

const abbreviate = (text, used) => {
  const terms = page.value.terms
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
    const number = page.value.refs.indexOf(piece.label) + 1
    const note = page.value.notes.find((item) => item.label === piece.label)
    return note ? h('sup', { class: 'np-footnote-ref', title: note.text.replace(/[`*_[\]]/g, '') }, h('a', { href: '#fn-' + piece.label }, String(number))) : text
  }
  if (piece.kind === 'keys') return keysNode(text.slice(2, -2))
  if (piece.kind === 'math') return h('span', { class: 'np-math' }, text.slice(1, -1))
  if (piece.kind === 'sub') return h('sub', text.slice(1, -1))
  if (piece.kind === 'sup') return h('sup', text.slice(1, -1))
  const marks = piece.marks ?? {}
  const nodes = marks.code || marks.link ? [text] : abbreviate(text, used)
  return wrapMarks(nodes, marks, marks.link ? page.value.titles[marks.link.href] : undefined)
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

const blockOf = (props) => props.engine.doc.value.blocks[props.node.id]

const view = (render) => defineComponent({ props: VIEW, setup: (props) => () => render(props) })

const cardOf = (content) => {
  const link = content[0]?.marks?.link
  const tail = textOf(content.slice(1))
  const attrs = link && /^\s*\{([^}]*)\}\s*$/.exec(tail)
  if (!attrs || !/\.np-card\b/.test(attrs[1])) return null
  const icon = /icon=(\S+)/.exec(attrs[1])?.[1]
  return h('a', { class: 'np-card', href: link.href }, [icon ? h('span', { class: 'np-card-icon' }, icon) : null, h('span', { class: 'np-card-title' }, textOf(content.slice(0, 1)))])
}

const Paragraph = view((props) => {
  const content = blockOf(props)?.content ?? []
  const text = textOf(content)
  if (!content.length) return h('p', { class: 'mar-be-text' }, [h('br')])
  const card = cardOf(content)
  if (card) return h('div', { class: 'np-card-wrap' }, card)
  const math = /^\$\$([\s\S]+)\$\$$/.exec(text.trim())
  if (math) return h('div', { class: 'np-math np-math-display' }, math[1].trim())
  const lead = text.charAt(0)
  if (lead === DT || lead === DD) {
    const [first, ...rest] = content
    const stripped = typeof first.insert === 'string' ? [{ ...first, insert: first.insert.slice(1) }, ...rest] : content
    return h('p', { class: ['mar-be-text', lead === DT ? 'np-dt' : 'np-dd'] }, inline(stripped))
  }
  return h('p', { class: 'mar-be-text' }, inline(content))
})

const Heading = view((props) => {
  const content = blockOf(props)?.content ?? []
  return h('h' + (Number(props.node.options.level) || 1), { class: 'mar-be-text', id: slug(textOf(content)) || undefined }, inline(content))
})

const Image = defineComponent({
  props: VIEW,
  setup(props) {
    const failed = ref(false)
    return () => {
      const { src, caption, light } = imageSource(String(props.node.options.src ?? ''))
      if (light) return h('div', { class: 'np-hidden' })
      const body = failed.value ? h('span', { class: 'np-img-missing' }, src) : h('img', { src, alt: caption, onError: () => (failed.value = true) })
      return caption ? h('figure', { class: 'np-figure' }, [body, h('figcaption', { class: 'np-figcaption' }, caption)]) : h('div', { class: 'np-image' }, body)
    }
  },
})

const Callout = defineComponent({
  props: VIEW,
  setup(props) {
    return () => {
      const options = props.node.options
      const variant = String(options.variant ?? 'info')
      const title = 'title' in options ? String(options.title) : sentence(variant)
      const inlineSide = options.inline === 'start' || options.inline === 'end' ? options.inline : ''
      const classes = ['np-callout', 'np-callout-' + variant, options.collapsible ? 'np-callout-collapsible' : '', inlineSide ? 'np-callout-inline np-callout-inline-' + inlineSide : '']
      const head = (tag) => h(tag, { class: 'np-callout-title' }, [h('span', { class: 'np-callout-glyph', 'aria-hidden': 'true' }, CALLOUT_GLYPHS[variant] ?? 'ℹ'), title])
      const body = h(NodeViewContent, { class: 'np-callout-body' })
      if (options.collapsible) return h('details', { class: classes, open: options.open === true }, [head('summary'), body])
      return h('div', { class: classes }, [title ? head('div') : null, body])
    }
  },
})

const Toggle = view((props) =>
  h('details', { class: 'np-details' }, [h('summary', { class: 'np-details-summary' }, String(props.node.options.summary || 'Details')), h(NodeViewContent, { class: 'np-details-body' })]))

const CodeBlock = defineComponent({
  props: VIEW,
  setup(props) {
    const copied = ref(false)
    return () => {
      const code = textOf(blockOf(props)?.content)
      const language = String(props.node.options.language ?? '')
      const label = language && language !== 'plaintext' ? language : 'text'
      const title = String(props.node.options.title ?? '')
      const copy = () => {
        navigator.clipboard?.writeText(code)
        copied.value = true
        setTimeout(() => (copied.value = false), 1200)
      }
      return h('div', { class: 'np-code' }, [
        h('div', { class: 'np-code-bar' }, [
          h('span', { class: title ? 'np-code-title' : 'np-code-lang' }, title || label),
          h('div', { class: 'np-code-tools' }, [title ? h('span', { class: 'np-code-lang-tag' }, label) : null, h('button', { class: 'np-code-copy', type: 'button', onClick: copy }, copied.value ? 'Copied' : 'Copy')]),
        ]),
        h('pre', h('code', { class: 'language-' + language }, code)),
      ])
    }
  },
})

const sanitize = (html) => {
  const doc = new DOMParser().parseFromString(html, 'text/html')
  for (const node of doc.querySelectorAll('script, style, iframe, object, embed, link, meta, base, form')) node.remove()
  for (const node of doc.querySelectorAll('*')) {
    for (const attr of Array.from(node.attributes)) {
      if (/^on/i.test(attr.name) || /^\s*javascript:/i.test(attr.value)) node.removeAttribute(attr.name)
    }
  }
  return doc.body.innerHTML
}

const Html = view((props) => h('div', { class: 'np-html', innerHTML: sanitize(String(props.node.options.html ?? '')) }))

registerBlockView({ type: 'paragraph', component: Paragraph })
registerBlockView({ type: 'heading', component: Heading })
registerBlockView({ type: 'image', component: Image })
registerBlockView({ type: 'callout', component: Callout })
registerBlockView({ type: 'toggle', component: Toggle })
registerBlockView({ type: 'codeBlock', component: CodeBlock })
registerBlockView({ type: 'html', component: Html })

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

const App = defineComponent({
  setup: () => () => {
    const current = page.value
    return h('div', { class: 'np-doc' }, [top(current.meta), h(MarBlockReader, { modelValue: current.body, contentType: 'markdown' }), notes(current.notes), tail(current.meta)])
  },
})

createApp(App).mount('#app')

window.marblocks = (value) => {
  page.value = prepare(value)
}
