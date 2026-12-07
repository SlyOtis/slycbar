import { createApp, h } from 'vue'
import { Art, board } from './art.js'
import './slides.css'

const post = (message) => window.webkit?.messageHandlers?.slides?.postMessage(message)

window.slides = {
  art(path, text, assets) {
    window.slidesAssets = assets
    board.open(path, text, post)
  },
  board,
}

createApp({ render: () => (board.state.path ? h(Art) : h('div', { class: 'empty' }, 'No drawing open')) }).mount('#app')
post({ type: 'ready' })
