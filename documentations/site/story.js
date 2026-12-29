// The browser hosts the controls. Only RenDot decides what happens next.
const story = document.querySelector('.story')
const find = selector => story.querySelector(selector)
const picture = find('canvas')
const line = find('.line')
const next = find('.advance')
const choices = find('.choices')
const star = find('.catch')
const back = find('.back')
const restart = find('.restart')
const expand = find('.expand')
const still = matchMedia('(prefers-reduced-motion: reduce)')
let send, previous, drag, moved

function zoom(on) {
  story.classList.toggle('expanded', on)
  document.querySelector('header').inert = document.querySelector('.intro').inert = on
  expand.setAttribute('aria-pressed', String(on))
  expand.title = on ? 'Close expanded story' : 'Expand story'
  expand.setAttribute('aria-label', expand.title)
  expand.querySelector('path').setAttribute('d', on
    ? 'M5 5l14 14M19 5 5 19'
    : 'M4 10V4h6m4 0h6v6m0 4v6h-6m-4 0H4v-6')
}
expand.onclick = () => zoom(!story.classList.contains('expanded'))
document.addEventListener('keydown', event => {
  if (event.key === 'Escape' && story.classList.contains('expanded')) {
    zoom(false)
    expand.focus({preventScroll:true})
  }
})
document.addEventListener('click', event => {
  if (story.classList.contains('expanded') && !event.composedPath().includes(story)) zoom(false)
})

story.onpointerdown = event => {
  if (event.target.closest('.tools')) return
  drag = event.clientX
  moved = false
}
story.onpointermove = event => {
  if (!previous?.world || previous.target) return
  const box = story.getBoundingClientRect()
  if (event.buttons && drag != null && Math.abs(event.clientX - drag) > 6) moved = true
  send('look', 2 * (event.clientX - box.left) / box.width - 1,
    2 * (event.clientY - box.top) / box.height - 1)
}
story.onpointerleave = () => {
  if (previous?.world) send('look', 0, 0)
}
next.onclick = event => {
  if (previous?.target || event.detail && moved) return
  send('next')
}
star.onclick = () => send('next')
back.onclick = () => send('back')
restart.onclick = () => send('restart')

window.registerStory = callback => { send = callback }
window.endStory = () => {
  story.classList.add('ended')
  next.hidden = true
  restart.focus({preventScroll:true})
}
window.showStory = json => {
  clearTimeout(timeout)
  const frame = JSON.parse(json)
  const menu = frame.choices.length > 0
  const finished = story.classList.contains('ended')
  story.classList.remove('ended')
  const refocus = finished || choices.contains(document.activeElement) || document.activeElement === next || document.activeElement === star
  story.setAttribute('aria-busy', 'false')
  story.dataset.world = frame.world
  story.dataset.theme = frame.theme
  find('.poster').hidden = true
  restart.disabled = next.disabled = false
  back.disabled = !frame.back
  next.hidden = menu
  next.tabIndex = frame.target ? -1 : 0
  star.hidden = !frame.target
  if (frame.target) {
    star.style.left = frame.target[0] * 100 + '%'
    star.style.top = frame.target[1] * 100 + 'cqw'
  }
  choices.hidden = !menu
  choices.replaceChildren()
  frame.choices.forEach((text, index) => {
    const option = document.createElement('button')
    option.textContent = text
    option.onclick = event => {
      if (!event.detail || !moved) send('choose', index)
    }
    choices.append(option)
  })
  line.textContent = frame.text
  if (refocus) (menu ? choices.firstChild : frame.target ? star : next).focus({preventScroll:true})
  if (!still.matches) {
    if (previous?.bg !== frame.bg || previous?.view !== frame.view) {
      picture.animate([{opacity:0.12}, {opacity:1}], {duration:440, easing:'ease-out'})
    }
    line.animate([{opacity:0,transform:'translateY(4px)'}, {opacity:1,transform:'none'}], {duration:200})
  }
  previous = frame
}
const timeout = setTimeout(() => {
  if (!previous) window.storyError('The story took too long to load.')
}, 60000)
window.storyError = error => {
  clearTimeout(timeout)
  console.error(error)
  story.setAttribute('aria-busy','false')
  next.hidden = next.disabled = false
  next.tabIndex = 0
  choices.hidden = star.hidden = true
  line.textContent = 'I couldn’t open the story. Check that WebGL 2 is enabled and tap here to retry.'
  next.onclick = () => location.reload()
}

async function loadStory() {
  const executable = '/docs/runtime/book'
  const engine = new Engine({
    executable, mainPack: 'intro.pck', canvas: picture,
    canvasResizePolicy: 0, focusCanvas: false, ensureCrossOriginIsolationHeaders: false,
    onExit: () => window.storyError('Godot exited.')
  })
  await engine.startGame()
}
loadStory().catch(window.storyError)
