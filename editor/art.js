import { h, reactive } from 'vue'
import { SceneGraph } from '@open-pencil/scene-graph'
import { createSVGNodes, renderNodesToSVG, nodeOutlinePath } from '@open-pencil/core/io/formats/svg'
import { getCanvasKit, setCanvasKitLocator } from '@open-pencil/core/canvaskit'

const tools = ['select', 'pen', 'rect', 'ellipse', 'text']
const operations = { union: 'Union', subtract: 'Difference', intersect: 'Intersect', exclude: 'XOR' }
const art = reactive({ path: '', tool: 'select', selected: [], tick: 0, view: { x: -40, y: -60, scale: 0.6 }, pen: null, editing: '', draft: '', drag: null })
const scene = { graph: null, page: null, boards: [] }
let post = () => {}
let gesture = null

const paint = (hex) => {
  const value = parseInt(String(hex).replace('#', '').padEnd(6, '0').slice(0, 6), 16)
  return { type: 'SOLID', color: { r: ((value >> 16) & 255) / 255, g: ((value >> 8) & 255) / 255, b: (value & 255) / 255, a: 1 }, opacity: 1, visible: true }
}

const hex = (fill) => {
  const c = fill?.color
  return c ? '#' + [c.r, c.g, c.b].map((v) => Math.round(v * 255).toString(16).padStart(2, '0')).join('') : ''
}

const get = (id) => scene.graph?.getNode(id)

const boardOf = (id) => scene.graph.closest(id, (one) => scene.boards.includes(one.id))?.id

const top = (id) => {
  let at = get(id)
  while (at && at.parentId && !scene.boards.includes(at.parentId)) at = get(at.parentId)
  return at && !scene.boards.includes(at.id) ? at.id : null
}

const unique = (name) => {
  const taken = new Set([...scene.graph.getAllNodes()].map((one) => one.name))
  if (!taken.has(name)) return name
  let n = 2
  while (taken.has(name + ' ' + n)) n++
  return name + ' ' + n
}

const build = (text) => {
  const graph = new SceneGraph()
  const page = graph.addPage('Art')
  scene.graph = graph
  scene.page = page
  scene.boards = []
  const marks = new Map()
  const parsed = text.trim() ? new DOMParser().parseFromString(text, 'image/svg+xml') : null
  for (const group of parsed?.querySelectorAll('[data-artboard]') || []) marks.set(group.getAttribute('id'), group.getAttribute('data-artboard').split(/\s+/).map(Number))
  const root = text.trim() ? createSVGNodes(graph, page.id, text) : null
  if (root && marks.size) {
    for (const child of graph.getChildren(root.id)) {
      const box = marks.get(child.name)
      if (!box) continue
      const frame = graph.createNode('FRAME', page.id, { name: child.name, x: box[0], y: box[1], width: box[2], height: box[3], fills: [], clipsContent: false })
      for (const inner of graph.getChildren(child.id)) {
        const at = graph.getAbsolutePosition(inner.id)
        graph.reparentNode(inner.id, frame.id)
        graph.updateNode(inner.id, { x: at.x - box[0], y: at.y - box[1] })
      }
      graph.deleteNode(child.id)
      scene.boards.push(frame.id)
    }
    if (graph.getChildren(root.id).length) {
      graph.updateNode(root.id, { name: unique('Artboard') })
      scene.boards.unshift(root.id)
    } else graph.deleteNode(root.id)
  } else if (root) {
    if (root.type !== 'FRAME') {
      const frame = graph.createNode('FRAME', page.id, { name: 'Artboard 1', x: 0, y: 0, width: Math.max(root.width, 100), height: Math.max(root.height, 100), fills: [] })
      graph.reparentNode(root.id, frame.id)
      scene.boards.push(frame.id)
    } else {
      graph.updateNode(root.id, { name: root.name === 'Frame' ? 'Artboard 1' : root.name, x: 0, y: 0 })
      scene.boards.push(root.id)
    }
  }
  if (!scene.boards.length) scene.boards.push(graph.createNode('FRAME', page.id, { name: 'Artboard 1', x: 0, y: 0, width: 1200, height: 800, fills: [paint('#ffffff')] }).id)
  const flatten = (id) => {
    for (const child of graph.getChildren(id)) {
      flatten(child.id)
      const kids = graph.getChildren(child.id)
      if (child.type !== 'GROUP' || kids.length !== 1 || kids[0].type !== 'VECTOR') continue
      const only = kids[0]
      const at = graph.getAbsolutePosition(only.id)
      const base = graph.getAbsolutePosition(id)
      const index = graph.getNode(id).childIds.indexOf(child.id)
      graph.reparentNode(only.id, id)
      graph.updateNode(only.id, { name: child.name, x: at.x - base.x, y: at.y - base.y })
      graph.insertChildAt(only.id, id, index)
      graph.deleteNode(child.id)
    }
  }
  scene.boards.forEach(flatten)
}

const serial = () => {
  const svg = renderNodesToSVG(scene.graph, scene.page.id, scene.boards, { layerIds: true, useAbsoluteBounds: true })
  if (!svg) return ''
  const doc = new DOMParser().parseFromString(svg, 'image/svg+xml')
  const groups = [...doc.documentElement.children].filter((one) => one.tagName === 'g')
  scene.boards.forEach((id, at) => {
    const frame = get(id)
    const group = groups.find((one) => one.getAttribute('id') === frame.name) || groups[at]
    group?.setAttribute('data-artboard', [frame.x, frame.y, frame.width, frame.height].map((v) => Math.round(v * 100) / 100).join(' '))
  })
  return '<?xml version="1.0" encoding="UTF-8"?>\n' + new XMLSerializer().serializeToString(doc.documentElement) + '\n'
}

const save = () => {
  art.tick++
  post({ type: 'draw', svg: serial() })
}

const point = (event) => {
  const rect = document.querySelector('.canvas').getBoundingClientRect()
  return { x: (event.clientX - rect.left) / art.view.scale + art.view.x, y: (event.clientY - rect.top) / art.view.scale + art.view.y }
}

const boardAt = (p) => scene.boards.find((id) => {
  const b = get(id)
  return p.x >= b.x && p.x <= b.x + b.width && p.y >= b.y && p.y <= b.y + b.height
})

const bounds = (id) => scene.graph.getAbsoluteBounds(id)

const hit = (p) => {
  const found = scene.graph.hitTestDeep(p.x, p.y, scene.page.id)
  return found ? top(found.id) : null
}

const scaleNetwork = (network, sx, sy) => ({
  ...network,
  vertices: network.vertices.map((v) => ({ ...v, x: v.x * sx, y: v.y * sy })),
  segments: network.segments.map((s) => ({ ...s, tangentStart: { x: s.tangentStart.x * sx, y: s.tangentStart.y * sy }, tangentEnd: { x: s.tangentEnd.x * sx, y: s.tangentEnd.y * sy } })),
})

const resize = (id, box) => {
  const one = get(id)
  const sx = box.width / Math.max(one.width, 0.01)
  const sy = box.height / Math.max(one.height, 0.01)
  if (one.type === 'VECTOR' && one.vectorNetwork) scene.graph.updateNode(id, { vectorNetwork: scaleNetwork(one.vectorNetwork, sx, sy) })
  if (one.type === 'GROUP') {
    for (const child of scene.graph.getChildren(id)) {
      resize(child.id, { x: child.x * sx, y: child.y * sy, width: child.width * sx, height: child.height * sy })
    }
  }
  scene.graph.updateNode(id, { x: box.x, y: box.y, width: box.width, height: box.height })
}

const press = (event) => {
  if (event.button !== 0 || art.editing) return
  const p = point(event)
  const label = event.target.closest('.label')
  const handle = event.target.closest('.handle')
  if (label) {
    const id = label.dataset.board
    gesture = { kind: 'board', from: p, id, start: { x: get(id).x, y: get(id).y } }
  } else if (handle && art.selected.length === 1) {
    const one = get(art.selected[0])
    gesture = { kind: 'resize', dir: handle.dataset.dir, from: p, id: one.id, start: { x: one.x, y: one.y, width: one.width, height: one.height } }
  } else if (art.tool === 'select') {
    const found = hit(p)
    if (found) {
      if (event.shiftKey) art.selected = art.selected.includes(found) ? art.selected.filter((id) => id !== found) : [...art.selected, found]
      else if (!art.selected.includes(found)) art.selected = [found]
      gesture = { kind: 'move', from: p, starts: new Map(art.selected.map((id) => [id, { x: get(id).x, y: get(id).y }])) }
    } else art.selected = []
  } else if (art.tool === 'pen') {
    const board = art.pen?.board || boardAt(p)
    if (!board) return
    const b = get(board)
    const local = { x: p.x - b.x, y: p.y - b.y }
    if (!art.pen) art.pen = { board, points: [] }
    const first = art.pen.points[0]
    if (first && art.pen.points.length > 2 && Math.hypot(first.x - local.x, first.y - local.y) < 8 / art.view.scale) return pen(true)
    art.pen.points.push({ x: local.x, y: local.y, out: { x: 0, y: 0 } })
    gesture = { kind: 'tangent', from: p }
  } else {
    const board = boardAt(p)
    if (!board) return
    const b = get(board)
    const type = art.tool === 'rect' ? 'RECTANGLE' : art.tool === 'ellipse' ? 'ELLIPSE' : 'TEXT'
    const made = scene.graph.createNode(type, board, {
      name: unique(art.tool === 'rect' ? 'Rectangle' : art.tool === 'ellipse' ? 'Ellipse' : 'Text'),
      x: p.x - b.x,
      y: p.y - b.y,
      width: type === 'TEXT' ? 240 : 1,
      height: type === 'TEXT' ? 48 : 1,
      text: type === 'TEXT' ? 'Text' : '',
      fontSize: 40,
      fontFamily: 'Inter',
      fills: [paint(type === 'TEXT' ? '#111111' : '#7c9cff')],
    })
    art.selected = [made.id]
    if (type === 'TEXT') {
      art.tool = 'select'
      return edit(made.id)
    }
    gesture = { kind: 'create', from: p, id: made.id, start: { x: made.x, y: made.y } }
  }
  if (gesture) {
    gesture.moved = false
    event.currentTarget.setPointerCapture(event.pointerId)
  }
  art.tick++
  event.preventDefault()
}

const drag = (event) => {
  if (!gesture) return
  const p = point(event)
  const dx = p.x - gesture.from.x
  const dy = p.y - gesture.from.y
  gesture.moved = gesture.moved || Math.hypot(dx, dy) > 1
  if (gesture.kind === 'move') for (const [id, s] of gesture.starts) scene.graph.updateNode(id, { x: s.x + dx, y: s.y + dy })
  if (gesture.kind === 'board') scene.graph.updateNode(gesture.id, { x: gesture.start.x + dx, y: gesture.start.y + dy })
  if (gesture.kind === 'create') {
    const box = { x: gesture.start.x + Math.min(0, dx), y: gesture.start.y + Math.min(0, dy), width: Math.max(1, Math.abs(dx)), height: Math.max(1, Math.abs(dy)) }
    if (event.shiftKey) box.width = box.height = Math.max(box.width, box.height)
    scene.graph.updateNode(gesture.id, box)
  }
  if (gesture.kind === 'resize') {
    const s = gesture.start
    const box = { ...s }
    if (gesture.dir.includes('e')) box.width = Math.max(1, s.width + dx)
    if (gesture.dir.includes('s')) box.height = Math.max(1, s.height + dy)
    if (gesture.dir.includes('w')) {
      box.width = Math.max(1, s.width - dx)
      box.x = s.x + s.width - box.width
    }
    if (gesture.dir.includes('n')) {
      box.height = Math.max(1, s.height - dy)
      box.y = s.y + s.height - box.height
    }
    if (event.shiftKey && gesture.dir.length === 2) box.height = (box.width * s.height) / s.width
    if (scene.boards.includes(gesture.id)) scene.graph.updateNode(gesture.id, box)
    else resize(gesture.id, box)
  }
  if (gesture.kind === 'tangent' && art.pen) {
    const last = art.pen.points[art.pen.points.length - 1]
    last.out = { x: dx, y: dy }
  }
  art.tick++
}

const release = () => {
  if (!gesture) return
  const done = gesture
  gesture = null
  if (done.kind === 'tangent') return art.tick++
  if (done.moved || done.kind === 'create') save()
}

const pen = (closed) => {
  const drawn = art.pen
  art.pen = null
  if (!drawn || drawn.points.length < 2) return art.tick++
  const xs = drawn.points.flatMap((p) => [p.x, p.x + p.out.x, p.x - p.out.x])
  const ys = drawn.points.flatMap((p) => [p.y, p.y + p.out.y, p.y - p.out.y])
  const x = Math.min(...xs)
  const y = Math.min(...ys)
  const vertices = drawn.points.map((p) => ({ x: p.x - x, y: p.y - y }))
  const count = closed ? vertices.length : vertices.length - 1
  const segments = []
  for (let at = 0; at < count; at++) {
    const a = drawn.points[at]
    const b = drawn.points[(at + 1) % vertices.length]
    segments.push({ start: at, end: (at + 1) % vertices.length, tangentStart: { ...a.out }, tangentEnd: { x: -b.out.x, y: -b.out.y } })
  }
  const network = { vertices, segments, regions: closed ? [{ windingRule: 'NONZERO', loops: [segments.map((_, at) => at)] }] : [] }
  const made = scene.graph.createNode('VECTOR', drawn.board, {
    name: unique('Path'),
    x,
    y,
    width: Math.max(1, Math.max(...xs) - x),
    height: Math.max(1, Math.max(...ys) - y),
    vectorNetwork: network,
    fills: closed ? [paint('#7c9cff')] : [],
    strokes: [paint('#111111')],
    strokeWeight: 3,
  })
  art.selected = [made.id]
  save()
}

const edit = (id) => {
  art.editing = id
  art.draft = get(id).text
  post({ type: 'editing', on: true })
  art.tick++
}

const finish = () => {
  const id = art.editing
  if (!id) return
  art.editing = ''
  post({ type: 'editing', on: false })
  const one = get(id)
  if (one && art.draft !== one.text) {
    const lines = art.draft.split('\n')
    scene.graph.updateNode(id, { text: art.draft, width: Math.max(40, Math.max(...lines.map((l) => l.length)) * one.fontSize * 0.58), height: lines.length * one.fontSize * 1.25 })
    save()
  }
  art.tick++
}

const shift = (d, dx, dy) => {
  const counts = { M: 2, L: 2, T: 2, C: 6, S: 4, Q: 4, H: 1, V: 1, A: 7, Z: 0 }
  let first = true
  return d.replace(/([MLTCSQHVAZmltcsqhvaz])([^MLTCSQHVAZmltcsqhvaz]*)/g, (_, command, rest) => {
    const values = (rest.match(/-?(?:\d*\.\d+|\d+)(?:e[-+]?\d+)?/gi) || []).map(Number)
    const upper = command.toUpperCase()
    const absolute = command === upper || (first && command === 'm')
    first = false
    if (!absolute || !counts[upper]) return command + values.join(' ')
    const moved = values.map((value, at) => {
      const slot = at % counts[upper]
      if (upper === 'H') return value + dx
      if (upper === 'V') return value + dy
      if (upper === 'A') return slot === 5 ? value + dx : slot === 6 ? value + dy : value
      return slot % 2 === 0 ? value + dx : value + dy
    })
    return (command === 'm' ? 'M' : command) + moved.join(' ')
  })
}

const svgPath = (ck, id) => {
  const one = get(id)
  if (one.type === 'GROUP') {
    const parts = scene.graph.getChildren(id).map((child) => svgPath(ck, child.id))
    if (!parts.length || parts.some((part) => !part)) return null
    for (const part of parts.slice(1)) {
      const joined = ck.Path.MakeFromOp(parts[0], part, ck.PathOp.Union)
      parts[0].delete()
      part.delete()
      parts[0] = joined
      if (!joined) return null
    }
    return parts[0]
  }
  const d = nodeOutlinePath(one)
  if (!d) return null
  const at = scene.graph.getAbsolutePosition(id)
  return ck.Path.MakeFromSVGString(shift(d, at.x, at.y))
}

const boolean = async (kind) => {
  if (art.selected.length < 2) return
  setCanvasKitLocator((file) => window.slidesAssets + '/' + file)
  const ck = await getCanvasKit()
  const ids = [...art.selected]
  const paths = ids.map((id) => svgPath(ck, id))
  if (paths.some((one) => !one)) return post({ type: 'status', text: 'only shapes and paths combine; text and groups do not' })
  let result = paths[0]
  for (const other of paths.slice(1)) {
    const next = ck.Path.MakeFromOp(result, other, ck.PathOp[operations[kind]])
    result.delete()
    result = next
    if (!result) return post({ type: 'status', text: 'the shapes did not combine' })
  }
  const d = result.toSVGString()
  const board = boardOf(ids[0])
  const b = get(board)
  const fill = hex(get(ids[0]).fills[0]) || '#7c9cff'
  const holder = createSVGNodes(scene.graph, board, `<svg xmlns="http://www.w3.org/2000/svg"><path d="${d}" fill="${fill}" transform="translate(${-b.x} ${-b.y})"/></svg>`)
  const vector = holder && [...scene.graph.getChildren(holder.id)].find((one) => one.type === 'VECTOR')
  if (vector) {
    const at = scene.graph.getAbsolutePosition(vector.id)
    scene.graph.reparentNode(vector.id, board)
    scene.graph.updateNode(vector.id, { name: unique(kind[0].toUpperCase() + kind.slice(1)), x: at.x - b.x, y: at.y - b.y })
    scene.graph.deleteNode(holder.id)
    ids.forEach((id) => scene.graph.deleteNode(id))
    art.selected = [vector.id]
  } else if (holder) scene.graph.deleteNode(holder.id)
  paths.slice(1).forEach((one) => one.delete())
  result.delete()
  save()
}

const group = () => {
  if (art.selected.length < 2) return
  const board = boardOf(art.selected[0])
  const b = get(board)
  const boxes = art.selected.map(bounds)
  const x = Math.min(...boxes.map((one) => one.x)) - b.x
  const y = Math.min(...boxes.map((one) => one.y)) - b.y
  const made = scene.graph.createNode('GROUP', board, { name: unique('Group'), x, y, width: Math.max(...boxes.map((one) => one.x + one.width)) - b.x - x, height: Math.max(...boxes.map((one) => one.y + one.height)) - b.y - y })
  for (const id of art.selected) {
    const at = scene.graph.getAbsolutePosition(id)
    scene.graph.reparentNode(id, made.id)
    scene.graph.updateNode(id, { x: at.x - b.x - x, y: at.y - b.y - y })
  }
  art.selected = [made.id]
  save()
}

const ungroup = () => {
  const groups = art.selected.filter((id) => get(id)?.type === 'GROUP')
  const freed = []
  for (const id of groups) {
    const parent = get(id).parentId
    const p = scene.graph.getAbsolutePosition(parent)
    for (const child of scene.graph.getChildren(id)) {
      const at = scene.graph.getAbsolutePosition(child.id)
      scene.graph.reparentNode(child.id, parent)
      scene.graph.updateNode(child.id, { x: at.x - p.x, y: at.y - p.y })
      freed.push(child.id)
    }
    scene.graph.deleteNode(id)
  }
  if (groups.length) {
    art.selected = freed
    save()
  }
}

const remove = () => {
  if (!art.selected.length) return
  art.selected.forEach((id) => scene.graph.deleteNode(id))
  art.selected = []
  save()
}

const layer = (to) => {
  for (const id of art.selected) {
    const one = get(id)
    const siblings = get(one.parentId).childIds
    const from = siblings.indexOf(id)
    const target = to === 'front' ? siblings.length - 1 : to === 'back' ? 0 : to === 'forward' ? Math.min(siblings.length - 1, from + 1) : Math.max(0, from - 1)
    scene.graph.insertChildAt(id, one.parentId, target)
  }
  save()
}

const artboard = () => {
  const last = get(scene.boards[scene.boards.length - 1])
  const made = scene.graph.createNode('FRAME', scene.page.id, { name: unique('Artboard'), x: last.x + last.width + 120, y: last.y, width: last.width, height: last.height, fills: [paint('#ffffff')] })
  scene.boards.push(made.id)
  save()
}

const style = (change) => {
  for (const id of art.selected) {
    const one = get(id)
    const next = {}
    if (change.fill !== undefined) next.fills = change.fill ? [paint(change.fill)] : []
    if (change.stroke !== undefined) next.strokes = change.stroke ? [paint(change.stroke)] : []
    if (change.weight !== undefined) next.strokeWeight = Number(change.weight)
    if (change.size !== undefined && one.type === 'TEXT') next.fontSize = Number(change.size)
    scene.graph.updateNode(id, next)
  }
  save()
}

const handles = ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w']

const drawn = (id) => {
  const svg = renderNodesToSVG(scene.graph, scene.page.id, [id], { xmlDeclaration: false, useAbsoluteBounds: true })
  return svg || ''
}

const at = (box) => ({ left: box.x + 'px', top: box.y + 'px', width: box.width + 'px', height: box.height + 'px' })

const overlay = () => {
  const parts = []
  for (const id of art.selected) {
    const one = get(id)
    if (!one) continue
    const box = bounds(id)
    parts.push(h('div', { key: 's' + id, class: 'sel', style: at(box) }, art.selected.length === 1 ? handles.map((dir) => h('div', { key: dir, class: 'handle ' + dir, 'data-dir': dir })) : []))
  }
  if (art.pen) {
    const b = get(art.pen.board)
    const d = art.pen.points.map((p, n) => {
      const prev = art.pen.points[n - 1]
      return n === 0 ? `M${p.x + b.x} ${p.y + b.y}` : `C${prev.x + prev.out.x + b.x} ${prev.y + prev.out.y + b.y} ${p.x - p.out.x + b.x} ${p.y - p.out.y + b.y} ${p.x + b.x} ${p.y + b.y}`
    }).join(' ')
    parts.push(h('svg', { key: 'pen', class: 'pen', innerHTML: `<path d="${d}"/>` + art.pen.points.map((p) => `<circle cx="${p.x + b.x}" cy="${p.y + b.y}" r="${4 / art.view.scale}"/>`).join('') }))
  }
  if (art.editing) {
    const one = get(art.editing)
    const box = bounds(art.editing)
    parts.push(h('textarea', {
      key: 'edit',
      class: 'edit',
      style: { ...at(box), fontSize: one.fontSize + 'px' },
      value: art.draft,
      onInput: (event) => (art.draft = event.target.value),
      onBlur: finish,
      onKeydown: (event) => {
        if (event.key === 'Enter' && event.metaKey) finish()
        event.stopPropagation()
      },
      onVnodeMounted: ({ el }) => el.focus(),
    }))
  }
  return parts
}

const layers = () => {
  const rows = []
  const walk = (id, depth) => {
    const one = get(id)
    rows.push(h('div', {
      key: id,
      class: 'layer' + (art.selected.includes(id) ? ' on' : '') + (one.visible ? '' : ' hidden'),
      style: { paddingLeft: 0.4 + depth * 0.9 + 'em' },
      draggable: !scene.boards.includes(id),
      onClick: () => {
        art.selected = scene.boards.includes(id) ? [] : [id]
        art.tick++
      },
      onDblclick: () => {
        const name = prompt('Name', one.name)
        if (name) {
          scene.graph.updateNode(id, { name: unique(name) })
          save()
        }
      },
      onDragstart: (event) => event.dataTransfer.setData('text/layer', id),
      onDragover: (event) => event.preventDefault(),
      onDrop: (event) => {
        event.preventDefault()
        const moving = event.dataTransfer.getData('text/layer')
        if (!moving || moving === id) return
        const target = scene.boards.includes(id) ? id : one.parentId
        const at = scene.boards.includes(id) ? get(id).childIds.length : get(target).childIds.indexOf(id) + 1
        const abs = scene.graph.getAbsolutePosition(moving)
        const base = scene.graph.getAbsolutePosition(target)
        scene.graph.reparentNode(moving, target)
        scene.graph.updateNode(moving, { x: abs.x - base.x, y: abs.y - base.y })
        scene.graph.insertChildAt(moving, target, Math.min(at, get(target).childIds.length - 1))
        save()
      },
    }, [
      h('span', { class: 'kind' }, scene.boards.includes(id) ? '▢' : one.type === 'TEXT' ? 'T' : one.type === 'GROUP' ? '❏' : '◆'),
      h('span', { class: 'name' }, one.name),
      scene.boards.includes(id) ? null : h('span', {
        class: 'eye',
        onClick: (event) => {
          event.stopPropagation()
          scene.graph.updateNode(id, { visible: !one.visible })
          save()
        },
      }, one.visible ? '●' : '○'),
    ]))
    if (one.type !== 'TEXT' && one.type !== 'VECTOR') [...one.childIds].reverse().forEach((child) => walk(child, depth + 1))
  }
  scene.boards.forEach((id) => walk(id, 0))
  return rows
}

export const Art = {
  setup() {
    return () => {
      art.tick
      if (!scene.graph) return h('div', { class: 'empty' }, 'No illustration open')
      const v = art.view
      return h('div', { class: 'art' }, [
        h('div', { class: 'tools' }, tools.map((tool) => h('button', { key: tool, class: art.tool === tool ? 'on' : '', onClick: () => (art.tool = tool) }, tool))),
        h('div', {
          class: 'canvas tool-' + art.tool,
          onPointerdown: press,
          onDblclick: (event) => {
            const found = hit(point(event))
            if (found && get(found).type === 'TEXT') edit(found)
            else if (art.pen) pen(false)
          },
          onWheel: (event) => {
            event.preventDefault()
            if (event.ctrlKey || event.metaKey) {
              const p = point(event)
              const scale = Math.min(8, Math.max(0.05, v.scale * Math.exp(-event.deltaY / 300)))
              v.x = p.x - (p.x - v.x) * (v.scale / scale)
              v.y = p.y - (p.y - v.y) * (v.scale / scale)
              v.scale = scale
            } else {
              v.x += event.deltaX / v.scale
              v.y += event.deltaY / v.scale
            }
          },
        }, [
          h('div', { class: 'world', style: { transform: `scale(${v.scale}) translate(${-v.x}px, ${-v.y}px)` } }, [
            ...scene.boards.map((id) => {
              const b = get(id)
              return h('div', { key: id, class: 'board', style: at(b) }, [
                h('div', { class: 'label', 'data-board': id, style: { fontSize: 12 / v.scale + 'px' } }, b.name),
                h('div', { class: 'ink', innerHTML: drawn(id) }),
              ])
            }),
            ...overlay(),
          ]),
        ]),
        h('aside', { class: 'layers' }, layers()),
      ])
    }
  },
}

window.addEventListener('pointermove', (event) => art.path && drag(event))
window.addEventListener('pointerup', () => art.path && release())
window.addEventListener('keydown', (event) => {
  if (!art.path || event.target.closest?.('input, textarea')) return
  const step = event.shiftKey ? 10 : 1
  const arrows = { ArrowLeft: [-step, 0], ArrowRight: [step, 0], ArrowUp: [0, -step], ArrowDown: [0, step] }
  if (arrows[event.key] && art.selected.length) {
    for (const id of art.selected) scene.graph.updateNode(id, { x: get(id).x + arrows[event.key][0], y: get(id).y + arrows[event.key][1] })
    save()
  } else if (['Backspace', 'Delete'].includes(event.key)) remove()
  else if (event.key === 'Enter' && art.pen) pen(false)
  else if (event.key === 'Escape' && art.pen) pen(false)
  else if (event.key === 'g' && event.metaKey && event.shiftKey) ungroup()
  else if (event.key === 'g' && event.metaKey) group()
  else if (!event.metaKey && { v: 'select', p: 'pen', m: 'rect', l: 'ellipse', t: 'text' }[event.key]) art.tool = { v: 'select', p: 'pen', m: 'rect', l: 'ellipse', t: 'text' }[event.key]
  else return
  event.preventDefault()
})

export const board = {
  state: art,
  open(path, text, send) {
    post = send
    const fresh = art.path !== path
    art.path = path
    build(text || '')
    if (fresh) art.selected = []
    art.selected = art.selected.filter((id) => get(id))
    art.tick++
  },
  close() {
    art.path = ''
  },
  tool(name) {
    if (tools.includes(name)) art.tool = name
  },
  select(names) {
    art.selected = [...scene.graph.getAllNodes()].filter((one) => names.includes(one.name) && !scene.boards.includes(one.id)).map((one) => one.id)
    art.tick++
  },
  boolean,
  group,
  ungroup,
  remove,
  layer,
  artboard,
  style,
  svg: serial,
}
