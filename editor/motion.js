import { h } from 'vue'

const ease = { linear: 'linear', in: 'ease-in', out: 'ease-out', both: 'ease-in-out' }

const state = (element, key) => ({
  frame: key?.frame || element.frame,
  opacity: key?.opacity ?? 1,
  rotation: key?.rotation ?? element.rotation ?? 0,
})

const look = (s, opacity) => ({
  left: s.frame[0] * 100 + '%',
  top: s.frame[1] * 100 + '%',
  width: s.frame[2] * 100 + '%',
  height: s.frame[3] * 100 + '%',
  opacity: opacity ?? s.opacity,
  transform: `rotate(${s.rotation}deg)`,
})

export const length = (slide) => Math.max(0.5, Number(slide?.duration) || Math.max(3, ...((slide?.elements || []).map((one) => (one.clip ? one.clip[0] + one.clip[1] : 0)))))

export const moving = (element) => Boolean(element.clip || element.keys?.length)

export const frames = (element, total) => {
  const [start, span] = element.clip || [0, total]
  const end = Math.min(total, start + span)
  const keys = [...(element.keys || [])].sort((a, b) => a.t - b.t)
  const points = []
  const first = state(element, keys[0])
  const last = state(element, keys[keys.length - 1])
  if (start > 0) points.push({ time: 0, ...look(first, 0) }, { time: start, ...look(first, 0) })
  points.push({ time: start, ...look(first) })
  for (const key of keys) points.push({ time: Math.max(start, Math.min(end, start + key.t)), ...look(state(element, key)), easing: ease[key.ease] || 'ease-in-out' })
  points.push({ time: end, ...look(last) })
  if (end < total) points.push({ time: end, ...look(last, 0) }, { time: total, ...look(last, 0) })
  return points.map(({ time, ...rest }) => ({ ...rest, offset: total > 0 ? Math.min(1, Math.max(0, time / total)) : 0 }))
}

export const play = (root, slide, at, running) => {
  const total = length(slide)
  const animations = []
  for (const element of slide?.elements || []) {
    if (!moving(element)) continue
    const target = root?.querySelector(`[data-id="${CSS.escape(element.id)}"]`)
    if (!target) continue
    for (const old of target.getAnimations()) old.cancel()
    const animation = target.animate(frames(element, total), { duration: total * 1000, fill: 'both' })
    animation.currentTime = at * 1000
    if (!running) animation.pause()
    animations.push(animation)
  }
  return animations
}

export const Timeline = {
  props: { slide: Object, at: Number, selected: Array, playing: Boolean },
  emits: ['seek', 'clip', 'key', 'play', 'length'],
  setup(props, { emit }) {
    let gesture = null
    const time = (event, bar) => {
      const rect = bar.getBoundingClientRect()
      return Math.max(0, Math.min(1, (event.clientX - rect.left) / rect.width)) * length(props.slide)
    }
    const press = (event, kind, element) => {
      const bar = event.currentTarget.closest('.lanes').querySelector('.ruler')
      const total = length(props.slide)
      gesture = { kind, element, bar, from: time(event, bar), clip: element?.clip ? [...element.clip] : [0, total] }
      event.currentTarget.setPointerCapture(event.pointerId)
      event.stopPropagation()
      if (kind === 'head') emit('seek', gesture.from)
    }
    const drag = (event) => {
      if (!gesture) return
      const t = time(event, gesture.bar)
      const total = length(props.slide)
      const dt = t - gesture.from
      if (gesture.kind === 'head') return emit('seek', t)
      const [start, span] = gesture.clip
      if (gesture.kind === 'move') gesture.next = [Math.max(0, Math.min(total - span, start + dt)), span]
      if (gesture.kind === 'tail') gesture.next = [start, Math.max(0.1, Math.min(total - start, span + dt))]
      if (gesture.kind === 'lead') gesture.next = [Math.max(0, Math.min(start + span - 0.1, start + dt)), Math.max(0.1, span - dt)]
      if (gesture.next) gesture.element.clip = gesture.next
    }
    const release = () => {
      if (gesture?.next) emit('clip', gesture.element.id, gesture.next.map((v) => Math.round(v * 100) / 100))
      gesture = null
    }
    return () => {
      const slide = props.slide
      if (!slide) return null
      const total = length(slide)
      const ticks = Array.from({ length: Math.floor(total) + 1 }, (_, n) => n)
      return h('div', { class: 'timeline', onPointermove: drag, onPointerup: release }, [
        h('div', { class: 'controls' }, [
          h('button', { onClick: () => emit('play') }, props.playing ? 'pause' : 'play'),
          h('span', { class: 'clock' }, props.at.toFixed(2) + ' / ' + total.toFixed(1) + ' s'),
          h('button', { disabled: !props.selected.length, onClick: () => emit('key') }, 'keyframe'),
          h('input', { class: 'span', type: 'number', min: 0.5, step: 0.5, value: total, onChange: (event) => emit('length', Number(event.target.value)) }),
        ]),
        h('div', { class: 'lanes', onPointerdown: (event) => press(event, 'head') }, [
          h('div', { class: 'ruler' }, ticks.map((n) => h('span', { key: n, style: { left: (n / total) * 100 + '%' } }, n + 's'))),
          ...slide.elements.map((element) => {
            const [start, span] = element.clip || [0, total]
            return h('div', { key: element.id, class: 'lane' + (props.selected.includes(element.id) ? ' on' : '') }, [
              h('span', { class: 'name' }, element.name),
              h('div', { class: 'clip' + (element.clip ? ' set' : ''), style: { left: (start / total) * 100 + '%', width: (span / total) * 100 + '%' }, onPointerdown: (event) => press(event, 'move', element) }, [
                h('i', { class: 'lead', onPointerdown: (event) => press(event, 'lead', element) }),
                ...(element.keys || []).map((key, n) => h('b', { key: n, class: 'key', style: { left: (key.t / span) * 100 + '%' } })),
                h('i', { class: 'tail', onPointerdown: (event) => press(event, 'tail', element) }),
              ]),
            ])
          }),
          h('div', { class: 'head', style: { left: `calc(6em + ${props.at / total} * (100% - 6em))` } }),
        ]),
      ])
    }
  },
}
