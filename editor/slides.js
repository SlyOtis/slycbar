import { createApp, h, nextTick, reactive } from 'vue'
import { SceneGraph } from '@open-pencil/scene-graph'
import { renderNodesToPPTX } from '@open-pencil/core/io'
import { renderNodesToSVG } from '@open-pencil/core/io/formats/svg'
import { Art, board } from './art.js'
import { Timeline, length, play } from './motion.js'
import './slides.css'

const W = 1920
const palette = { background: '#16171a', surface: '#22242a', text: '#f2f2f2', muted: '#9a9ca3', accent: '#7c9cff', accent2: '#ff9f6b' }
const ladder = { small: 0.8, body: 1, lead: 1.25, h3: 1.563, h2: 1.953, h1: 2.441 }
const reach = 0.01
const handles = ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w']
const state = reactive({ deck: null, at: 0, tick: 0, selected: [], guides: [], marquee: null, editing: '', draft: '', present: -1, over: -1, time: 0, playing: false })
const scene = { graph: null, page: null, frames: [], meta: new Map(), ids: new Map(), height: 1080 }
let gesture = null
let nudged = null

const post = (message) => window.webkit?.messageHandlers?.slides?.postMessage(message)

const tall = (aspect) => {
  const [a, b] = String(aspect || '16/9').split(/[/:x]/).map(Number)
  return a > 0 && b > 0 ? Math.round((W * b) / a) : 1080
}

const colour = (role) => state.deck?.spec?.colors?.[role] || palette[role] || role

const rgb = (hex) => {
  const value = parseInt(String(hex).replace('#', '').padEnd(6, '0').slice(0, 6), 16)
  return { r: ((value >> 16) & 255) / 255, g: ((value >> 8) & 255) / 255, b: (value & 255) / 255, a: 1 }
}

const solid = (hex) => [{ type: 'SOLID', color: rgb(hex), opacity: 1, visible: true }]

const size = (step) => {
  const given = state.deck?.spec?.type?.steps?.[step]
  const rem = given ? parseFloat(given) : ladder[step] || 1
  return Number.isFinite(rem) ? rem : 1
}

const resolve = (src) => {
  if (!src || /^[a-z]+:/i.test(src)) return src
  const dir = (state.deck?.path || '').replace(/\/[^/]*$/, '')
  return 'slyed://file' + encodeURI(src.startsWith('/') ? src : dir + '/' + src)
}

const plain = (element) => element.text.split('\n').filter((line) => !/^\s*(```|~~~)/.test(line)).map((line) => line.replace(/^\s*(#{1,6}\s|[-*+]\s|\d+[.)]\s|>\s?)/, '').replace(/[*_`]/g, '')).join('\n')

const kindOf = (element) => (element.kind === 'shape' ? (element.shape === 'ellipse' ? 'ELLIPSE' : element.shape === 'line' || element.shape === 'arrow' ? 'LINE' : 'RECTANGLE') : ['image', 'scene'].includes(element.kind) ? 'RECTANGLE' : 'TEXT')

const build = (deck) => {
  const graph = new SceneGraph()
  const page = graph.addPage(deck.id)
  const H = tall(deck.aspect)
  scene.meta = new Map()
  scene.ids = new Map()
  scene.frames = deck.slides.map((slide, at) => {
    const frame = graph.createNode('FRAME', page.id, { name: slide.id, x: at * (W + 200), y: 0, width: W, height: H, fills: solid(colour('background')), clipsContent: true })
    for (const element of [...slide.elements].sort((a, b) => a.z - b.z)) {
      const [x, y, w, hh] = element.frame
      const style = element.style || {}
      const type = kindOf(element)
      const node = graph.createNode(type, frame.id, {
        name: element.id,
        x: x * W,
        y: y * H,
        width: w * W,
        height: hh * H,
        rotation: element.rotation || 0,
        text: type === 'TEXT' ? plain(element) : '',
        fontSize: size(style.type) * 40,
        fontFamily: deck.spec?.type?.family || 'Inter',
        fontWeight: style.weight === 'bold' ? 700 : 400,
        textAlignHorizontal: (style.align || 'left').toUpperCase(),
        fills: ['image', 'scene'].includes(element.kind) ? [] : solid(colour(element.kind === 'shape' ? style.fill || 'accent' : style.color || 'text')),
        strokes: type === 'LINE' ? [{ type: 'SOLID', color: rgb(colour(style.fill || 'accent')), opacity: 1, visible: true }] : [],
        strokeWeight: type === 'LINE' ? 5 : 0,
      })
      scene.meta.set(node.id, element)
      scene.ids.set(element.id, node.id)
    }
    return frame.id
  })
  scene.graph = graph
  scene.page = page
  scene.height = H
}

const escape = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

const inline = (text) =>
  escape(text.replace(/\s*\{#[A-Za-z][\w-]*\}\s*$/, ''))
    .replace(/\*\*([^*]+)\*\*/g, '<b>$1</b>')
    .replace(/(^|[^*])\*([^*]+)\*/g, '$1<i>$2</i>')
    .replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/\[([^\]]+)\]\(([^)]+)\)/g, '<u>$1</u>')

const markup = (element) => {
  const lines = element.text.split('\n')
  switch (element.kind) {
    case 'heading':
      return inline(lines[0].replace(/^\s*#{1,6}\s*/, ''))
    case 'list': {
      const ordered = /^\s*\d/.test(lines[0])
      const items = lines.filter((line) => /^\s*([-*+]|\d+[.)])\s/.test(line)).map((line) => '<li>' + inline(line.replace(/^\s*([-*+]|\d+[.)])\s/, '')) + '</li>')
      return (ordered ? '<ol>' : '<ul>') + items.join('') + (ordered ? '</ol>' : '</ul>')
    }
    case 'quote':
      return lines.map((line) => inline(line.replace(/^\s*>\s?/, ''))).join('<br>')
    case 'code':
      return '<pre>' + escape(lines.slice(1, /^\s*(```|~~~)/.test(lines[lines.length - 1]) ? -1 : undefined).join('\n')) + '</pre>'
    case 'table': {
      const rows = lines.filter((line) => !/^\s*\|?\s*:?-{2,}/.test(line)).map((line) => line.trim().replace(/\s*\{#[A-Za-z][\w-]*\}\s*$/, '').replace(/^\||\|$/g, '').split('|'))
      return '<table>' + rows.map((cells, at) => '<tr>' + cells.map((cell) => (at === 0 ? '<th>' : '<td>') + inline(cell.trim()) + (at === 0 ? '</th>' : '</td>')).join('') + '</tr>').join('') + '</table>'
    }
    default:
      return lines.map(inline).join('<br>')
  }
}

const hex = (fill) => {
  const c = fill?.color
  return c ? '#' + [c.r, c.g, c.b].map((v) => Math.round(v * 255).toString(16).padStart(2, '0')).join('') : 'transparent'
}

const frac = (node) => [node.x / W, node.y / scene.height, node.width / W, node.height / scene.height]

const box = ([x, y, w, hh], turn) => ({ left: x * 100 + '%', top: y * 100 + '%', width: w * 100 + '%', height: hh * 100 + '%', transform: turn ? `rotate(${turn}deg)` : undefined })

const node = (id) => scene.graph?.getNode(scene.ids.get(id))

const current = () => state.deck?.slides[Math.min(state.at, state.deck.slides.length - 1)]

const draw = (one) => {
  const element = scene.meta.get(one.id)
  if (!element) return null
  const style = element.style || {}
  const look = box(frac(one), one.rotation)
  let inner = null
  if (one.type === 'TEXT') {
    Object.assign(look, { color: hex(one.fills[0]), fontSize: `calc(${one.fontSize / 40} * var(--rem))`, fontWeight: one.fontWeight, textAlign: style.align || 'left', fontFamily: one.fontFamily + ', -apple-system, system-ui, sans-serif' })
    inner = h('div', { class: 'text ' + element.kind, innerHTML: markup(element) })
  } else if (element.kind === 'image') {
    inner = h('img', { src: resolve(element.src), draggable: false })
  } else if (element.kind === 'scene') {
    inner = h('div', { class: 'scene' }, 'three.js scene')
  } else if (one.type === 'LINE') {
    inner = h('div', { class: 'line ' + element.shape, style: { borderColor: hex(one.strokes[0]) } })
  } else {
    look.background = hex(one.fills[0])
    look.borderRadius = one.type === 'ELLIPSE' ? '50%' : `calc(${size('small') / 4} * var(--rem))`
  }
  return h('div', { key: one.id, class: 'el ' + element.kind, 'data-id': element.id, style: look }, inner ? [inner] : [])
}

const bounds = (ids) => {
  const boxes = ids.map(node).filter(Boolean).map(frac)
  if (!boxes.length) return null
  const x = Math.min(...boxes.map((b) => b[0]))
  const y = Math.min(...boxes.map((b) => b[1]))
  return [x, y, Math.max(...boxes.map((b) => b[0] + b[2])) - x, Math.max(...boxes.map((b) => b[1] + b[3])) - y]
}

const chrome = () => {
  const parts = []
  for (const id of state.selected) {
    const one = node(id)
    if (one) parts.push(h('div', { key: 'sel' + id, class: 'sel', style: box(frac(one), one.rotation) }))
  }
  const all = bounds(state.selected)
  if (all && state.selected.length) {
    parts.push(h('div', { key: 'grip', class: 'grip', style: box(all) }, handles.map((dir) => h('div', { key: dir, class: 'handle ' + dir, 'data-dir': dir }))))
  }
  for (const guide of state.guides) {
    parts.push(h('div', { key: 'g' + guide.axis + guide.at, class: 'guide ' + guide.axis, style: guide.axis === 'x' ? { left: guide.at * 100 + '%' } : { top: guide.at * 100 + '%' } }))
  }
  if (state.marquee) parts.push(h('div', { key: 'marquee', class: 'marquee', style: box(state.marquee) }))
  if (state.editing) {
    const one = node(state.editing)
    if (one) {
      parts.push(h('textarea', {
        key: 'edit',
        class: 'edit',
        style: box(frac(one)),
        value: state.draft,
        onInput: (event) => (state.draft = event.target.value),
        onBlur: finish,
        onKeydown: (event) => {
          if (event.key === 'Escape') {
            state.editing = ''
            post({ type: 'editing', on: false })
          } else if (event.key === 'Enter' && event.metaKey) finish()
          event.stopPropagation()
        },
        onVnodeMounted: ({ el }) => el.focus(),
      }))
    }
  }
  return parts
}

const Slide = {
  props: { frame: String, small: Boolean, edit: Boolean },
  setup(props) {
    return () => {
      state.tick
      const frame = scene.graph?.getNode(props.frame)
      if (!frame) return null
      const children = scene.graph.getChildren(frame.id).map(draw)
      return h('div', {
        class: 'slide' + (props.small ? ' small' : '') + (props.edit ? ' edit' : ''),
        style: { aspectRatio: `${W} / ${scene.height}`, background: hex(frame.fills[0]) },
        onPointerdown: props.edit ? press : undefined,
        onDblclick: props.edit ? open : undefined,
      }, props.edit ? [...children, ...chrome()] : children)
    }
  },
}

const thumbs = () => {
  const list = scene.frames.map((frame, n) =>
    h('div', {
      key: frame,
      class: 'thumb' + (n === state.at ? ' on' : '') + (n === state.over ? ' over' : ''),
      draggable: true,
      onClick: () => go(n),
      onDragstart: (event) => event.dataTransfer.setData('text/slide', String(n)),
      onDragover: (event) => {
        event.preventDefault()
        state.over = n
      },
      onDragleave: () => (state.over = -1),
      onDrop: (event) => {
        event.preventDefault()
        reorder(Number(event.dataTransfer.getData('text/slide')), n)
      },
    }, [h('span', { class: 'n' }, String(n + 1)), h(Slide, { frame, small: true })]),
  )
  list.push(h('div', {
    key: 'tail',
    class: 'tail' + (state.over === scene.frames.length ? ' over' : ''),
    onDragover: (event) => {
      event.preventDefault()
      state.over = scene.frames.length
    },
    onDrop: (event) => {
      event.preventDefault()
      reorder(Number(event.dataTransfer.getData('text/slide')), scene.frames.length)
    },
  }))
  return list
}

const App = {
  setup() {
    return () => {
      state.tick
      if (board.state.path) return h(Art)
      const deck = state.deck
      if (!deck) return h('div', { class: 'empty' }, 'No deck open')
      if (state.present >= 0) return h('div', { class: 'present', style: { '--ratio': W / scene.height } }, [h(Slide, { frame: scene.frames[state.present] })])
      const at = Math.min(state.at, scene.frames.length - 1)
      return h('div', { class: 'deck' }, [
        h('aside', { class: 'sorter' }, thumbs()),
        h('main', { class: 'stage' }, [
          h('div', { class: 'frame', style: { '--ratio': W / scene.height } }, [h(Slide, { frame: scene.frames[at], edit: true })]),
          h(Timeline, {
            slide: deck.slides[at],
            at: state.time,
            selected: state.selected,
            playing: state.playing,
            onSeek: seek,
            onClip: (id, clip) => apply([{ op: 'clip.set', element: id, start: clip[0], duration: clip[1] }]),
            onKey: () => apply(state.selected.map(key)),
            onPlay: toggle,
            onLength: (seconds) => seconds > 0 && apply([{ op: 'slide.update', slide: deck.slides[at].id, duration: seconds }]),
          }),
          deck.slides[at]?.notes ? h('div', { class: 'notes' }, deck.slides[at].notes) : null,
        ]),
      ])
    }
  },
}

const apply = (ops) => ops.length && post({ type: 'apply', ops })

let live = []
let clock = 0

const animate = async () => {
  await nextTick()
  live.forEach((one) => one.cancel())
  live = []
  const shown = state.present >= 0 ? state.present : state.at
  const root = document.querySelector(state.present >= 0 ? '.present .slide' : '.stage .slide')
  const slide = state.deck?.slides[shown]
  if (!root || !slide || (state.present < 0 && !state.playing && state.time === 0)) return
  live = play(root, slide, state.time, state.playing)
}

const seek = (t) => {
  state.playing = false
  cancelAnimationFrame(clock)
  state.time = Math.round(t * 100) / 100
  animate()
}

const toggle = () => {
  cancelAnimationFrame(clock)
  if (state.playing) {
    state.playing = false
    return animate()
  }
  const total = length(current())
  if (state.time >= total) state.time = 0
  state.playing = true
  const began = performance.now() - state.time * 1000
  animate()
  const run = () => {
    if (!state.playing) return
    state.time = Math.min(total, (performance.now() - began) / 1000)
    if (state.time >= total) {
      state.playing = false
      return animate()
    }
    clock = requestAnimationFrame(run)
  }
  clock = requestAnimationFrame(run)
}

const key = (id) => {
  const element = current()?.elements.find((one) => one.id === id)
  const t = Math.round(Math.max(0, state.time - (element?.clip?.[0] || 0)) * 100) / 100
  const frame = frac(node(id)).map((v) => Math.round(v * 1000) / 1000)
  const keys = (element?.keys || []).filter((one) => Math.abs(one.t - t) > 0.05).concat([{ t, frame, opacity: 1, rotation: element?.rotation || 0 }])
  return { op: 'keys.set', element: id, keys }
}

const select = (ids) => {
  state.selected = ids
  post({ type: 'select', ids, slide: current()?.id })
}

const members = (id) => {
  const element = current()?.elements.find((one) => one.id === id)
  if (!element?.group) return [id]
  return current().elements.filter((one) => one.group === element.group).map((one) => one.id)
}

const spot = (event, slide) => {
  const rect = slide.getBoundingClientRect()
  return [(event.clientX - rect.left) / rect.width, (event.clientY - rect.top) / rect.height]
}

const press = (event) => {
  if (event.button !== 0 || state.editing) return
  live.forEach((one) => one.cancel())
  live = []
  const slide = event.currentTarget
  const at = spot(event, slide)
  const handle = event.target.closest('.handle')
  const hit = event.target.closest('.el')?.dataset.id
  if (handle) {
    gesture = { kind: 'resize', dir: handle.dataset.dir, slide, from: at, start: bounds(state.selected), originals: new Map(state.selected.map((id) => [id, frac(node(id))])) }
  } else if (hit) {
    const group = event.altKey ? [hit] : members(hit)
    if (event.shiftKey) select(state.selected.includes(hit) ? state.selected.filter((id) => !group.includes(id)) : [...new Set([...state.selected, ...group])])
    else if (!state.selected.includes(hit)) select(group)
    gesture = { kind: 'move', slide, from: at, originals: new Map(state.selected.map((id) => [id, frac(node(id))])) }
  } else {
    if (!event.shiftKey) select([])
    gesture = { kind: 'marquee', slide, from: at, kept: [...state.selected] }
  }
  gesture.moved = false
  slide.setPointerCapture(event.pointerId)
  event.preventDefault()
}

const snap = (box, moving) => {
  const others = current().elements.filter((one) => !moving.includes(one.id)).map((one) => node(one.id)).filter(Boolean).map(frac)
  const lines = { x: [0, 0.5, 1, ...others.flatMap((b) => [b[0], b[0] + b[2] / 2, b[0] + b[2]])], y: [0, 0.5, 1, ...others.flatMap((b) => [b[1], b[1] + b[3] / 2, b[1] + b[3]])] }
  const shift = { x: 0, y: 0 }
  const guides = []
  for (const axis of ['x', 'y']) {
    const start = axis === 'x' ? box[0] : box[1]
    const length = axis === 'x' ? box[2] : box[3]
    let best = null
    for (const edge of [start, start + length / 2, start + length]) {
      for (const line of lines[axis]) {
        const gap = line - edge
        if (Math.abs(gap) < reach && (!best || Math.abs(gap) < Math.abs(best.gap))) best = { gap, line }
      }
    }
    if (best) {
      shift[axis] = best.gap
      guides.push({ axis, at: best.line })
    }
  }
  state.guides = guides
  return shift
}

const place = (id, [x, y, w, hh]) => scene.graph.updateNode(scene.ids.get(id), { x: x * W, y: y * scene.height, width: w * W, height: hh * scene.height })

const drag = (event) => {
  if (!gesture) return
  const at = spot(event, gesture.slide)
  const dx = at[0] - gesture.from[0]
  const dy = at[1] - gesture.from[1]
  if (!gesture.moved && Math.hypot(dx, dy) < 0.003) return
  gesture.moved = true
  if (gesture.kind === 'marquee') {
    const area = [Math.min(at[0], gesture.from[0]), Math.min(at[1], gesture.from[1]), Math.abs(dx), Math.abs(dy)]
    state.marquee = area
    const inside = current().elements.filter((one) => {
      const b = frac(node(one.id))
      return b[0] < area[0] + area[2] && b[0] + b[2] > area[0] && b[1] < area[1] + area[3] && b[1] + b[3] > area[1]
    }).flatMap((one) => members(one.id))
    state.selected = [...new Set([...gesture.kept, ...inside])]
    return
  }
  if (gesture.kind === 'move') {
    const moving = [...gesture.originals.keys()]
    const all = bounds(moving)
    const start = [...gesture.originals.values()]
    const base = [Math.min(...start.map((b) => b[0])), Math.min(...start.map((b) => b[1])), all[2], all[3]]
    const shift = event.metaKey ? { x: 0, y: 0 } : snap([base[0] + dx, base[1] + dy, base[2], base[3]], moving)
    if (event.metaKey) state.guides = []
    for (const [id, b] of gesture.originals) place(id, [b[0] + dx + shift.x, b[1] + dy + shift.y, b[2], b[3]])
  } else {
    const [x, y, w, hh] = gesture.start
    const dir = gesture.dir
    let nx = x, ny = y, nw = w, nh = hh
    if (dir.includes('e')) nw = Math.max(0.01, w + dx)
    if (dir.includes('s')) nh = Math.max(0.01, hh + dy)
    if (dir.includes('w')) {
      nw = Math.max(0.01, w - dx)
      nx = x + w - nw
    }
    if (dir.includes('n')) {
      nh = Math.max(0.01, hh - dy)
      ny = y + hh - nh
    }
    if (event.shiftKey && dir.length === 2) {
      const ratio = (w * W) / (hh * scene.height)
      nh = (nw * W) / ratio / scene.height
      if (dir.includes('n')) ny = y + hh - nh
    }
    for (const [id, b] of gesture.originals) {
      const fx = (b[0] - x) / w, fy = (b[1] - y) / hh, fw = b[2] / w, fh = b[3] / hh
      place(id, [nx + fx * nw, ny + fy * nh, fw * nw, fh * nh])
    }
  }
  state.tick++
}

const moves = (ids) => ids.map((id) => ({ op: 'element.move', element: id, frame: frac(node(id)).map((v) => Math.round(v * 1000) / 1000) }))

const release = () => {
  if (!gesture) return
  const done = gesture
  gesture = null
  state.guides = []
  state.marquee = null
  if (done.kind === 'marquee') return select(state.selected)
  if (done.moved) {
    const ids = [...done.originals.keys()]
    const keyed = ids.filter((id) => {
      const element = current()?.elements.find((one) => one.id === id)
      return element?.keys?.length || (element?.clip && state.time > 0)
    })
    apply([...moves(ids.filter((id) => !keyed.includes(id))), ...keyed.map(key)])
  }
  state.tick++
}

const open = (event) => {
  const id = event.target.closest('.el')?.dataset.id
  const element = current()?.elements.find((one) => one.id === id)
  if (!element || ['shape', 'image', 'scene'].includes(element.kind)) return
  state.editing = id
  state.draft = element.text
  post({ type: 'editing', on: true })
}

const finish = () => {
  if (!state.editing) return
  const id = state.editing
  const element = current()?.elements.find((one) => one.id === id)
  state.editing = ''
  post({ type: 'editing', on: false })
  if (element && state.draft !== element.text) apply([{ op: 'element.update', element: id, text: state.draft }])
}

const reorder = (from, to) => {
  state.over = -1
  const slides = state.deck.slides
  if (!(from >= 0) || to === from || to === from + 1) return
  apply([{ op: 'slide.move', slide: slides[from].id, after: to === 0 ? '' : slides[to - 1].id }])
  state.at = to > from ? to - 1 : to
}

const go = (n) => {
  if (!state.deck) return
  state.playing = false
  state.time = 0
  state.at = Math.max(0, Math.min(state.deck.slides.length - 1, n))
  state.selected = []
  post({ type: 'at', at: state.at, slide: state.deck.slides[state.at]?.id })
  post({ type: 'select', ids: [], slide: state.deck.slides[state.at]?.id })
}

const nudge = (dx, dy) => {
  for (const id of state.selected) {
    const b = frac(node(id))
    place(id, [b[0] + dx, b[1] + dy, b[2], b[3]])
  }
  state.tick++
  clearTimeout(nudged)
  const ids = [...state.selected]
  nudged = setTimeout(() => apply(moves(ids)), 400)
}

const groups = () => [...new Set(state.selected.map((id) => current()?.elements.find((one) => one.id === id)?.group).filter(Boolean))]

window.addEventListener('pointermove', drag)
window.addEventListener('pointerup', release)
window.addEventListener('keydown', (event) => {
  if (event.target.closest?.('input, textarea, [contenteditable]') || state.present >= 0 || board.state.path) return
  const step = event.shiftKey ? 0.02 : 0.005
  const arrows = { ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, -step], ArrowDown: [0, step] }
  if (arrows[event.key] && state.selected.length && !event.metaKey) nudge(...arrows[event.key])
  else if (['ArrowDown', 'ArrowRight', 'PageDown'].includes(event.key) && !event.metaKey) go(state.at + 1)
  else if (['ArrowUp', 'ArrowLeft', 'PageUp'].includes(event.key) && !event.metaKey) go(state.at - 1)
  else if (['Backspace', 'Delete'].includes(event.key) && state.selected.length) window.slides.remove()
  else if (event.key === 'g' && event.metaKey && event.shiftKey) window.slides.ungroup()
  else if (event.key === 'g' && event.metaKey) window.slides.group()
  else if (event.key === 'd' && event.metaKey && state.selected.length) window.slides.duplicate()
  else if (event.key === 'a' && event.metaKey) select(current().elements.map((one) => one.id))
  else if (event.key === 'Escape' && state.selected.length) select([])
  else return
  event.preventDefault()
})

const fills = async () => {
  for (const [id, element] of scene.meta) {
    if (element.kind !== 'image') continue
    try {
      const bytes = new Uint8Array(await (await fetch(resolve(element.src))).arrayBuffer())
      const hash = 'img' + id.replace(/\W/g, '')
      scene.graph.images.set(hash, bytes)
      scene.graph.updateNode(id, { fills: [{ type: 'IMAGE', imageHash: hash, imageScaleMode: 'FIT', color: rgb('#000000'), opacity: 1, visible: true }] })
    } catch {}
  }
}

const base64 = (bytes) => {
  let text = ''
  for (let at = 0; at < bytes.length; at += 32768) text += String.fromCharCode(...bytes.subarray(at, at + 32768))
  return btoa(text)
}

const frame = () => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)))

window.slides = {
  load(deck, at) {
    board.close()
    build(deck)
    state.deck = deck
    if (typeof at === 'number') state.at = at
    state.at = Math.max(0, Math.min(state.at, deck.slides.length - 1))
    const live = new Set(current()?.elements.map((one) => one.id))
    state.selected = state.selected.filter((id) => live.has(id))
    state.tick++
    animate()
  },
  go,
  select,
  box() {
    const rect = document.querySelector('.present .slide')?.getBoundingClientRect()
    return rect ? [rect.x, rect.y, rect.width, rect.height] : []
  },
  lengths: () => (state.deck?.slides || []).map(length),
  transitions: () => (state.deck?.slides || []).map((one) => one.transition || ''),
  insert(kind, extra = {}) {
    const slide = current()
    if (!slide) return
    const frames = { heading: [0.07, 0.08, 0.86, 0.14], image: [0.3, 0.25, 0.4, 0.5], shape: [0.4, 0.4, 0.2, 0.2], scene: [0.25, 0.2, 0.5, 0.6] }
    apply([{ op: 'element.create', slide: slide.id, kind, frame: frames[kind] || [0.2, 0.4, 0.6, 0.15], ...extra }])
  },
  remove() {
    apply(state.selected.map((id) => ({ op: 'element.delete', element: id })))
    state.selected = []
  },
  duplicate() {
    const slide = current()
    apply(state.selected.map((id) => slide.elements.find((one) => one.id === id)).filter(Boolean).map((one) => {
      const b = frac(node(one.id))
      const raw = one.text.replace(/\s*\{#[A-Za-z][\w-]*\}\s*$/m, '')
      return { op: 'element.create', slide: slide.id, kind: one.kind, text: raw, src: one.src, shape: one.shape, frame: [b[0] + 0.02, b[1] + 0.02, b[2], b[3]].map((v) => Math.round(v * 1000) / 1000) }
    }))
  },
  align(to) {
    if (state.selected.length) apply([{ op: 'align', elements: [...state.selected], to }])
  },
  layer(to) {
    apply(state.selected.map((id) => ({ op: 'layer', element: id, to })))
  },
  group() {
    if (state.selected.length >= 2) apply([{ op: 'group', elements: [...state.selected] }])
  },
  ungroup() {
    apply(groups().map((group) => ({ op: 'ungroup', slide: current().id, group })))
  },
  style(change) {
    apply(state.selected.map((id) => ({ op: 'style.set', element: id, ...change })))
  },
  async present(n, t = 0) {
    state.present = n
    state.time = t
    state.playing = false
    state.tick++
    await frame()
    await animate()
    await Promise.all([...document.images].map((img) => (img.complete ? null : new Promise((done) => (img.onload = img.onerror = done)))))
    await frame()
    return scene.frames.length
  },
  async edit() {
    state.present = -1
    state.time = 0
    state.tick++
    await frame()
  },
  art(path, text, assets) {
    window.slidesAssets = assets
    board.open(path, text, post)
    state.tick++
  },
  board,
  svg() {
    return scene.frames.map((frame) => renderNodesToSVG(scene.graph, scene.page.id, [frame], { useAbsoluteBounds: true }) || '')
  },
  async pptx() {
    await fills()
    const bytes = await renderNodesToPPTX(scene.graph, scene.page.id, scene.frames, { rasterize: async () => null })
    build(state.deck)
    state.tick++
    return bytes ? base64(bytes) : ''
  },
}

createApp(App).mount('#app')
post({ type: 'ready' })
