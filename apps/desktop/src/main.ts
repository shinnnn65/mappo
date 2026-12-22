import { createApp } from 'vue'
import App from './App.vue'
import './style.css'

if (navigator.platform.startsWith('Mac')) document.documentElement.classList.add('mac')
import Icon from './Icon.vue'
import { toast } from './workbench'
const app = createApp(App)
app.component('Icon', Icon)
app.config.errorHandler = error => toast(String(error))
app.mount('#app')
