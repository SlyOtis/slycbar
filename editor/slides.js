import { createApp, h, reactive } from 'vue'
import { SceneGraph } from '@open-pencil/scene-graph'
import './slides.css'

const W = 1920
const palette = { background: '#16171a', surface: '#22242a', text: '#f2f2f2', muted: '#9a9ca3', accent: '#7c9cff', accent2: '#ff9f6b' }
const ladder = { small: 0.8, body: 1, lead: 1.25, h3: 1.563, h2: 1.953, h1: 2.441 }
const state = reactive({ deck: null, at: 0, tick: 0 })
const scene = { graph: null, page: null, frames: [], meta: new Map(), height: 1080 }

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

const plain = (element) => element.text.split('\n').map((line) => line.replace(/^\s*(#{1,6}\s|[-*+]\s|\d+[.)]\s|>\s?)/, '').replace(/[*_`]/g, '')).join('\n')

const kindOf = (element) => (element.kind === 'shape' ? (element.shape === 'ellipse' ? 'ELLIPSE' : element.shape === 'line' || element.shape === 'arrow' ? 'LINE' : 'RECTANGLE') : element.kind === 'image' ? 'RECTANGLE' : 'TEXT')

const build = (deck) => {
  const graph = new SceneGraph()
  const page = graph.addPage(deck.id)
  const H = tall(deck.aspect)
  scene.meta = new Map()
  scene.frames = deck.slides.map((slide, at) => {
    const frame = graph.createNode('FRAME', page.id, { name: slide.id, x: at * (W + 200), y: 0, width: W, height: H, fills: solid(colour('background')), clipsContent: true })
    for (const element of [...slide.elements].sort((a, b) => a.z - b.z)) {
      const [x, y, w, hh] = element.frame
      const style = element.style || {}
      const node = graph.createNode(kindOf(element), frame.id, {
        name: element.id,
        x: x * W,
        y: y * H,
        width: w * W,
        height: hh * H,
        rotation: element.rotation || 0,
        text: kindOf(element) === 'TEXT' ? plain(element) : '',
        fontSize: size(style.type) * 40,
        fontFamily: state.deck?.spec?.type?.family || 'Inter',
        fontWeight: style.weight === 'bold' ? 700 : 400,
        textAlignHorizontal: (style.align || 'left').toUpperCase(),
        fills: element.kind === 'image' ? [] : solid(colour(element.kind === 'shape' ? style.fill || 'accent' : style.color || 'text')),
      })
      scene.meta.set(node.id, element)
    }
    return frame.id
  })
  scene.graph = graph
  scene.page = page
  scene.height = H
}

const escape = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

const inline = (text) =>
  escape(text)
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
      return '<pre>' + escape(lines.slice(1, lines[lines.length - 1].trim().startsWith(lines[0].trim().slice(0, 3)) ? -1 : undefined).join('\n')) + '</pre>'
    case 'table': {
      const rows = lines.filter((line) => !/^\s*\|?\s*:?-{2,}/.test(line)).map((line) => line.trim().replace(/^\||\|$/g, '').split('|'))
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

const box = (node) => ({
  left: (node.x / W) * 100 + '%',
  top: (node.y / scene.height) * 100 + '%',
  width: (node.width / W) * 100 + '%',
  height: (node.height / scene.height) * 100 + '%',
  transform: node.rotation ? `rotate(${node.rotation}deg)` : undefined,
})

const draw = (node) => {
  const element = scene.meta.get(node.id)
  if (!element) return null
  const style = element.style || {}
  const look = { ...box(node) }
  let inner = null
  if (node.type === 'TEXT') {
    Object.assign(look, { color: hex(node.fills[0]), fontSize: `calc(${node.fontSize / 40} * var(--rem))`, fontWeight: node.fontWeight, textAlign: style.align || 'left', fontFamily: node.fontFamily + ', -apple-system, system-ui, sans-serif' })
    inner = h('div', { class: 'text ' + element.kind, innerHTML: markup(element) })
  } else if (element.kind === 'image') {
    inner = h('img', { src: element.src, draggable: false })
  } else if (node.type === 'LINE') {
    inner = h('div', { class: 'line ' + element.shape, style: { borderColor: hex(node.fills[0]) } })
  } else {
    look.background = hex(node.fills[0])
    look.borderRadius = node.type === 'ELLIPSE' ? '50%' : `calc(${size('small') / 4} * var(--rem))`
  }
  return h('div', { key: node.id, class: 'el ' + element.kind, 'data-id': element.id, style: look }, inner ? [inner] : [])
}

const Slide = {
  props: { frame: String, small: Boolean },
  setup(props) {
    return () => {
      state.tick
      const frame = scene.graph?.getNode(props.frame)
      if (!frame) return null
      return h('div', { class: 'slide' + (props.small ? ' small' : ''), style: { aspectRatio: `${W} / ${scene.height}`, background: hex(frame.fills[0]) } }, scene.graph.getChildren(frame.id).map(draw))
    }
  },
}

const App = {
  setup() {
    return () => {
      const deck = state.deck
      if (!deck) return h('div', { class: 'empty' }, 'No deck open')
      const at = Math.min(state.at, scene.frames.length - 1)
      return h('div', { class: 'deck' }, [
        h('aside', { class: 'sorter' }, scene.frames.map((frame, n) =>
          h('div', { key: frame, class: 'thumb' + (n === at ? ' on' : ''), onClick: () => go(n) }, [h('span', { class: 'n' }, String(n + 1)), h(Slide, { frame, small: true })]),
        )),
        h('main', { class: 'stage' }, [h('div', { class: 'frame', style: { '--ratio': W / scene.height } }, [h(Slide, { frame: scene.frames[at] })]), deck.slides[at]?.notes ? h('div', { class: 'notes' }, deck.slides[at].notes) : null]),
      ])
    }
  },
}

const go = (n) => {
  if (!state.deck) return
  state.at = Math.max(0, Math.min(state.deck.slides.length - 1, n))
  post({ type: 'at', at: state.at, slide: state.deck.slides[state.at]?.id })
}

window.addEventListener('keydown', (event) => {
  if (event.target.closest?.('input, textarea, [contenteditable]')) return
  if (['ArrowDown', 'ArrowRight', 'PageDown'].includes(event.key) && !event.metaKey) go(state.at + 1)
  else if (['ArrowUp', 'ArrowLeft', 'PageUp'].includes(event.key) && !event.metaKey) go(state.at - 1)
  else return
  event.preventDefault()
})

window.slides = {
  load(deck, at) {
    build(deck)
    state.deck = deck
    if (typeof at === 'number') state.at = at
    state.at = Math.min(state.at, deck.slides.length - 1)
    state.tick++
  },
  go,
}

createApp(App).mount('#app')
post({ type: 'ready' })
