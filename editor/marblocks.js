import { createApp, h, ref } from 'vue'
import { MarBlockReader } from '@nimling/marblocks'
import '@nimling/marblocks/dist/style.css'
import './marblocks.css'

const text = ref('')

createApp({ render: () => h(MarBlockReader, { modelValue: text.value, contentType: 'markdown' }) }).mount('#app')

window.marblocks = (value) => {
  text.value = value
}
