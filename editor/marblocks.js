import '@nimling/marblocks/dist/element/style.css'
import './marblocks.css'

let lib = null
let editor = null
const marDocumentFromMarkdown = (text) => lib.requireFormat('markdown', 'read')(text)
const marDocumentToMarkdown = (doc) => lib.requireFormat('markdown', 'write')(doc)
const normalize = (doc) => lib.normalize(doc)

const FENCE = /^ {0,3}(`{3,}|~{3,})/
const FRONT = /^\uFEFF?---[ \t]*\r?\n(?:[^\n]*\n)*?(?:---|\.\.\.)[ \t]*\r?(?:\n|$)/
const YAML_LINE = /^(?:\s*$|\s*#|\s*-(?:\s|$)|\s+\S|[\w.-]+\s*:)/
const SLASH = new Set(['Text', 'Heading 1', 'Heading 2', 'Heading 3', 'Heading 4', 'Bulleted list', 'Numbered list', 'Task list', 'Quote', 'Code block', 'Mermaid diagram', 'Divider', 'Table', 'Toggle', 'Callout'])
const KEYS = new Set(['Enter', 'ArrowUp', 'ArrowDown', 'Escape'])
const POST_DELAY = 400
const GROUP_LIMIT = 200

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
    else el.setAttribute(key, value === true ? '' : String(value))
  }
  el.append(...kids(children))
  return el
}

const frontOf = (text) => {
  const found = FRONT.exec(text)?.[0] ?? ''
  return found.replace(/\r?\n$/, '').split(/\r?\n/).slice(1, -1).every((line) => YAML_LINE.test(line)) ? found : ''
}

const registerViews = (registerBlockView) => {
  registerBlockView({
    type: 'codeBlock',
    mount: (props) => {
      let current = props
      const name = h('span')
      const tag = h('span', { class: 'np-code-lang-tag' })
      const copy = h('button', { class: 'np-code-copy', type: 'button' }, 'Copy')
      const area = h('textarea', { class: 'np-code-input', spellcheck: 'false', wrap: 'off' })
      const el = h('div', { class: 'np-code' }, [h('div', { class: 'np-code-bar' }, [name, h('div', { class: 'np-code-tools' }, [tag, copy])]), area])
      area.addEventListener('input', () => current.setText(area.value))
      copy.addEventListener('click', () => {
        navigator.clipboard?.writeText(area.value)
        copy.textContent = 'Copied'
        setTimeout(() => (copy.textContent = 'Copy'), 1200)
      })
      const update = (next) => {
        current = next
        const { node } = next
        const code = node.textContent
        const language = String(node.options.language ?? '')
        const title = String(node.options.title ?? '')
        const label = language && language !== 'plaintext' ? language : 'text'
        el.setAttribute('data-block-id', node.id)
        name.className = title ? 'np-code-title' : 'np-code-lang'
        name.textContent = title || label
        tag.textContent = label
        tag.style.display = title ? '' : 'none'
        if (area.value !== code) area.value = code
        area.rows = code.split('\n').length
        area.readOnly = !next.editable
      }
      update(props)
      return { el, update }
    },
  })

  registerBlockView({
    type: 'orderedList',
    mount: (props, children) => {
      const el = h('ol', children)
      const update = (next) => {
        const { id, options } = next.node
        el.setAttribute('data-block-id', id)
        el.className = next.class
        if (Number.isInteger(options.start) && options.start !== 1) el.setAttribute('start', options.start)
        else el.removeAttribute('start')
      }
      update(props)
      return { el, update }
    },
  })
}

const sigOf = (doc, id) => marDocumentToMarkdown({ ...doc, root: [id], frontmatter: [] }).trim()

const rootsOf = (doc) => doc.root.map((id) => ({ id, sig: sigOf(doc, id), start: Number.isInteger(doc.blocks[id].options.start) ? doc.blocks[id].options.start : 1 })).filter((root) => root.sig)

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
  const lead = /^\uFEFF?(?:[ \t]*\r?\n)*/.exec(rest)[0]
  const trimmed = rest.slice(lead.length).trimEnd()
  const core = trimmed.replace(/\r\n/g, '\n')
  const layout = { lead, trail: rest.slice(lead.length + trimmed.length), eol: rest.includes('\r\n') ? '\r\n' : '\n', front: '' }
  const whole = { ...layout, doc: core, units: null }
  if (marDocumentFromMarkdown(rest).frontmatter.length) return whole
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
    if (!unit) return whole
    units.push(unit)
    at += unit.sigs.length
    i = unit.next
  }
  if (at !== roots.length) return whole
  const doc = normalize(marDocumentFromMarkdown(core))
  doc.blocks = { ...doc.blocks }
  const ids = rootsOf(doc).map((root) => root.id)
  for (const unit of units) {
    const lists = unit.sigs.map((_, x) => doc.blocks[ids[unit.from + x]]).filter((block) => block.kind === 'orderedList')
    const first = lists.length === 1 ? /^(\d+)[.)][ \t]/m.exec(unit.text.replace(/^(`{3,}|~{3,})[\s\S]*?^\1/gm, '')) : null
    unit.start = first ? Number(first[1]) : 1
    if (unit.start !== 1) doc.blocks[lists[0].id] = { ...lists[0], options: { ...lists[0].options, start: unit.start } }
  }
  const owner = units.flatMap((unit, index) => unit.sigs.map(() => index))
  return { ...layout, doc, units, owner, sigs: roots.map((root) => root.sig) }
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
  if (!source.units) return source.front + source.lead + marDocumentToMarkdown(doc).replace(/\n/g, source.eol) + source.trail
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
const open = new Map()

const flush = () => {
  if (!source) return
  const text = compose(source, editor.engine.doc.value)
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

const place = (el, anchor, host = el) => {
  const rect = rectOf(anchor)
  const below = window.innerHeight - rect.bottom
  const flip = below < 192 && rect.top > below
  el.style.maxHeight = (flip ? rect.top : below) - 12 + 'px'
  if (anchor instanceof Element) {
    el.classList.toggle('np-menu-up', flip)
    if (host.parentNode !== anchor) anchor.append(host)
    return
  }
  el.classList.add('np-menu-fixed')
  el.style.top = flip ? '' : rect.bottom + 4 + 'px'
  el.style.bottom = flip ? window.innerHeight - rect.top + 4 + 'px' : ''
  el.style.left = 'max(0.5rem, min(' + rect.left + 'px, calc(100vw - 20.5rem)))'
  if (host.parentNode !== menuEl) menuEl.append(host)
}

const row = (title, note, active, onClick) =>
  h('button', { type: 'button', class: ['np-menu-row', active ? 'np-menu-active' : ''], onMousedown: (event) => event.preventDefault(), onClick }, [h('span', { class: 'np-menu-title' }, title), note ? h('span', { class: 'np-menu-note' }, note) : null])

const slashMenu = (overlay) => {
  const el = h('div', { class: 'np-menu', role: 'listbox' })
  const draw = () => {
    const { state } = overlay.props
    el.hidden = !rectOf(overlay.anchor) || state.loading || !state.items.length
    if (el.hidden) return
    place(el, overlay.anchor)
    fill(el, state.items.map((item, index) => {
      const entry = row(item.title, item.description, index === state.selectedIndex, () => overlay.on.select(index))
      entry.addEventListener('mouseenter', () => overlay.on['update:selectedIndex'](index))
      return entry
    }))
    el.querySelector('.np-menu-active')?.scrollIntoView({ block: 'nearest' })
  }
  open.set(overlay.id, { el, overlay, stop: overlay.props.subscribe(draw) })
  draw()
}

const blockMenu = (overlay) => {
  const el = h('div', { class: 'np-menu', role: 'menu', tabindex: '-1' })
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
  let cursor = 0
  const rows = () => [...el.querySelectorAll('.np-menu-row')]
  const mark = () => rows().forEach((entry, index) => {
    entry.classList.toggle('np-menu-cursor', index === cursor)
    if (index === cursor) entry.scrollIntoView({ block: 'nearest' })
  })
  const draw = () => {
    place(el, overlay.anchor, host)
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
        event.stopPropagation()
        option.input.apply(input.value)
        done()
      })
      queueMicrotask(() => input.focus())
      return [entry, h('div', { class: 'np-menu-sub' }, input)]
    }))
    cursor = Math.min(cursor, rows().length - 1)
    mark()
  }
  el.addEventListener('keydown', (event) => {
    if (event.key === 'Escape') {
      event.preventDefault()
      event.stopPropagation()
      done()
      return
    }
    if (event.target !== el) return
    const step = event.key === 'ArrowDown' ? 1 : event.key === 'ArrowUp' ? -1 : 0
    if (!step && event.key !== 'Enter') return
    event.preventDefault()
    event.stopPropagation()
    const all = rows()
    if (step) {
      cursor = (cursor + step + all.length) % all.length
      mark()
      return
    }
    all[cursor]?.click()
    if (open.has(overlay.id)) el.focus({ preventScroll: true })
  })
  open.set(overlay.id, { el: host, overlay })
  draw()
  el.focus({ preventScroll: true })
}

const openOverlay = (overlay) => {
  closeOverlay(overlay.id)
  if (overlay.type === 'slashMenu') slashMenu(overlay)
  else if (overlay.type === 'blockMenu') blockMenu(overlay)
}

const editorEl = h('div', { class: 'np-editor' })
const menuEl = h('div', { class: 'np-overlays' })
const docEl = h('div', { class: 'np-doc' }, [editorEl, menuEl])
docEl.addEventListener('keydown', (event) => {
  const menu = [...open.values()].find((held) => held.overlay.type === 'slashMenu')
  if (menu && !menu.overlay.props.state.items.length && KEYS.has(event.key)) event.stopPropagation()
}, true)
document.getElementById('app').append(docEl)


const reading = window.marblocksRead === true
document.documentElement.classList.toggle('np-read', reading)

const measure = () => window.webkit?.messageHandlers?.height?.postMessage(Math.ceil(editorEl.getBoundingClientRect().height))

const apply = reading
  ? (value) => {
      const { doc } = mapSource(value.replace(/\r\n?/g, '\n'))
      editor.engine.setContent(typeof doc === 'string' ? normalize(marDocumentFromMarkdown(doc)) : doc)
      measure()
    }
  : (value) => {
      const echo = pending.lastIndexOf(value)
      if (value === shown || echo >= 0) {
        pending = pending.slice(echo + 1)
        return
      }
      clearTimeout(timer)
      pending = []
      shown = value
      const front = frontOf(value)
      source = mapSource(value.slice(front.length))
      source.front = front
      editor.engine.setContent(source.doc)
    }

const ready = (reading ? import('@nimling/marblocks/element/reader') : import('@nimling/marblocks/element')).then(async (entry) => {
  lib = entry
  await entry.loadFormats([() => import('@nimling/marblocks/formats/markdown')])
  await entry.loadBlockPlugins([() => import('@nimling/marblocks/plugins/containers')])
  registerViews(entry.registerBlockView)
  if (reading) {
    editor = entry.mountBlockReader(editorEl, { contentType: 'markdown' })
    new ResizeObserver(measure).observe(editorEl)
    return
  }
  editor = entry.mountBlockEditor(editorEl, {
    contentType: 'markdown',
    slashCommands: entry.resolveSlashCommands(undefined).filter((command) => SLASH.has(command.title)),
    onChange: schedule,
    onOpenOverlay: openOverlay,
    onCloseOverlay: closeOverlay,
  })
})

window.marblocks = (value) => {
  ready.then(() => apply(value))
}
