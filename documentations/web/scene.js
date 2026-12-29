import {lettering,reading} from './type.js'

const canvas=document.createElement('canvas')
Object.assign(canvas,{id:'preview',width:1024,height:614,tabIndex:-1})
canvas.setAttribute('aria-hidden','true')
const drafts=new Map()
let loading,callback,receive,expanded,audible,serial=0
const surfaces=new Map()
const labels=new Map()
const captions=new Map()
const cleanup=[]
export const onLeave=fn=>cleanup.push(fn)
export function dispose(){
  closeZoom()
  while(cleanup.length)cleanup.pop()()
  receive=null
}
function zoom(stage,on){
  expanded=on?stage:null
  const b=stage.querySelector('.expand')
  b.setAttribute('aria-label',on?'Close preview':'Expand preview')
  b.innerHTML=icon(on?'x':'full')
  stage.classList.toggle('zoom',on)
  document.body.classList.toggle('focus',on)
  for(const el of $$('header,aside,.intro,.editor,.stage,.tip,#turn,.guide'))
    el.inert=on&&el!==stage
  b.focus({preventScroll:true})
}
export function closeZoom(){if(expanded)zoom(expanded,false)}
document.addEventListener('click',e=>{if(expanded&&!e.composedPath().includes(expanded))closeZoom()})

function engine(){
  if(loading)return loading
  loading=new Promise((resolve,reject)=>{
    // The WebGL surface stays mounted. Only a finished Godot frame can
    // update the 2D canvas owned by its requesting example.
    document.body.append(canvas)
    window.paintText=(id,ticket,y)=>labels.get(id)?.(ticket,y)
    window.readBook=(id,ticket,data)=>captions.get(id)?.(ticket,JSON.parse(data))
    window.paintBook=(id,ticket,turning,status,finished)=>surfaces.get(id)?.(ticket,turning,status,finished)
    window.registerBook=cb=>{callback=cb;requestAnimationFrame(()=>resolve())}
    window.presentBook=text=>receive?.(JSON.parse(text))
    const script=document.createElement('script')
    script.src='runtime/book.js'
    script.onload=()=>{
      try{
        const executable='runtime/book'
        const runtime=new Engine({executable,mainPack:executable+'.pck',canvas,
          canvasResizePolicy:0,focusCanvas:false,ensureCrossOriginIsolationHeaders:false,
          onExit:()=>reject(new Error('Preview exited'))})
        // Avoid overlapping the two large downloads on the local preview server.
        runtime.init(executable).then(()=>runtime.startGame()).catch(reject)
      }catch(e){reject(e)}
    }
    script.onerror=reject
    document.head.append(script)
  })
  return loading
}
const initial=e=>Object.fromEntries(Object.entries(e.inputs).map(([key,spec])=>[key,Array.isArray(spec)?spec[0]:spec]))
const titles={bg:'Background',place:'Position',face:'Expression',style:'Text style',line:'Dialogue',reply:'Next line',one:'First option',two:'Second option',a:'First response',b:'Second response'}
const fill=(base,values,inputs)=>base.replace(/%(\w+)%/g,(_,k)=>Array.isArray(inputs[k])?
  values[k]:values[k].replaceAll('\\','\\\\').replaceAll('"','\\"'))
const labelFor=(demo,key,val)=>demo.labels?.[key]?.[val]||val
const color=word=>/^(dot|guide|bg|music|audio_filter|filters|story|stage)$/.test(word)?'ident':
  /^(set|invoke|scene|scene3d|camera3d|parallax|at|with|show|hide|window|voice|sustain|define|default|label|return|jump|call|menu|if|else|elif|in|pass|pause|play|stop|extend|nvl|func|var|extends|await|true|false|for|and|or|not|from|transform|class_name)$/.test(word)?'kw':
  /^(\d+(\.\d+)?|True|None|False)$/.test(word)?'identifier':''
function tokens(parent,raw,field){
  let inside=false
  for(const part of raw.split(/(%\w+%|"|\b[A-Za-z_0-9]+\b)/)){
    if(!part)continue
    if(/^%\w+%$/.test(part)){parent.append(field(part.slice(1,-1)));continue}
    if(part==='"')inside=!inside
    const span=document.createElement('span')
    span.textContent=part
    span.className=(inside||part==='"')?'str':color(part)
    parent.append(span)
  }
}
function fit(el){
  const length=Array.from(el.value).reduce((n,c)=>n+(c.codePointAt(0)>0x2e7f?1.8:1),0)
  el.style.width=(Math.max(1,length)+(el.tagName==='SELECT'?3.6:.52))+'ch'
}
export function scene(part,e,index){
  const root=$('#lesson').content.firstElementChild.cloneNode(true)
  root.dataset.demo=e.id
  // Only the focused editor or story field owns this paste. The offscreen
  // Godot canvas otherwise receives a second copy through its window hook.
  root.addEventListener('paste',ev=>ev.stopPropagation())
  part.append(root)
  const q=sel=>root.querySelector(sel)
  for(const el of root.querySelectorAll('[data-icon]'))el.innerHTML=icon(el.dataset.icon)
  const stage=q('.stage'), hint=q('.hint'), surface=q('.actor')
  const live=q('.live span'), code=q('.lines'), box=q('.box'), step=q('.advance'), choices=q('.options')
  const file=q('.filebar span:nth-child(2)')
  if(e.links){
    step.after(box)
    box.classList.add('linked')
  }
  if(!drafts.has(e.id))drafts.set(e.id,{values:initial(e),steps:[]})
  const state=drafts.get(e.id)
  let phase
  if(e.inspect==='phase'){
    const graph=document.createElement('figure')
    graph.className='log phase'
    graph.innerHTML='<figcaption>Two milliseconds at 1 kHz · Dotted input, solid output</figcaption><canvas width="980" height="154"></canvas>'
    phase=graph.lastChild
    root.after(graph)
  }
  let detachAudio
  function activateAudio(){
    // Forward the user gesture to Godot’s canvas. Never start audio merely
    // because an example became visible or a reference selected a field.
    if(!e.listen||!callback)return
    audible=e.id
    for(const type of ['keydown','keyup'])
      canvas.dispatchEvent(new KeyboardEvent(type,{key:'Enter',code:'Enter',cancelable:true}))
  }
  if(e.listen){
    state.steps=[]
    const silence=()=>{
      if(audible===e.id)audible=null
      callback?.(JSON.stringify({silence:e.id}))
    }
    const onVisibility=()=>{if(document.hidden)silence()}
    const observer=new IntersectionObserver(([entry])=>{if(!entry.isIntersecting)silence()})
    observer.observe(stage)
    document.addEventListener('visibilitychange',onVisibility)
    detachAudio=()=>{silence();observer.disconnect();document.removeEventListener('visibilitychange',onVisibility)}
  }
  const history=document.createElement('div')
  history.className='history'
  const initialHint=e.hint||'Change the highlighted values. Click the picture to continue.'
  let revision=0,timer,action,tab=0,source=e.code,disposed=false
  const stop=()=>{clearTimeout(timer);action?.stop?.();captions.delete(e.id);action=null}
  let ticket=0,blocking=false
  surfaces.set(e.id,(stamp,turning,status,finished)=>{
    if(stamp!==ticket||disposed)return
    surface.getContext('2d').drawImage(canvas,0,0)
    blocking=turning
    box.style.visibility=turning?'hidden':''
    if(status&&hint.textContent!==status)hint.textContent=status
    if(finished)queueMicrotask(()=>{if(stamp===ticket&&!disposed)advance('finished')})
  })
  if(e.plate!=null){
    const strip=document.createElement('canvas')
    strip.width=800
    strip.height=120
    strip.setAttribute('aria-hidden','true')
    box.append(strip)
    box.classList.add('with-effect')
    const context=strip.getContext('2d')
    let visible=false
    const observer=new IntersectionObserver(([entry])=>{visible=entry.isIntersecting},{rootMargin:'140px'})
    observer.observe(strip)
    labels.set(e.id,(stamp,y)=>{
      if(!visible||stamp!==ticket||disposed)return
      context.drawImage(canvas,0,y,strip.width,strip.height,0,0,strip.width,strip.height)
    })
    if(e.pointer){
      step.onpointermove=event=>{
        const r=strip.getBoundingClientRect()
        callback?.(JSON.stringify({id:e.id,pointer:[(event.clientX-r.left)*800/r.width,(event.clientY-r.top)*120/r.height+e.plate*120]}))
      }
      step.onpointerleave=()=>callback?.(JSON.stringify({id:e.id,pointer:[-500,-500]}))
    }
    root.release=()=>{labels.delete(e.id);observer.disconnect()}
  }
  root.dispose=()=>{
    if(disposed)return
    disposed=true
    surfaces.delete(e.id)
    detachAudio?.()
    root.release?.()
    callback?.(JSON.stringify({leave:e.id}))
    stop()
  }
  onLeave(root.dispose)
  function advance(value=0){
    if(e.panel?.cycle && state.steps.length===e.panel.cycle)state.steps=[]
    if(state.steps.length===24)return run('replay')
    state.steps.push(value)
    run('step')
  }
  if(e.history){
    for(const key of e.history==='snapshot'?['save','load']:['back','forward']){
      const b=document.createElement('button')
      b.textContent=key[0].toUpperCase()+key.slice(1)
      b.dataset.step=key
      b.onclick=()=>advance(key)
      history.append(b)
    }
    stage.append(history)
  }
  if(e.files){
    const files=document.createElement('div')
    files.className='files'
    for(const [i,fn] of ['start.rds','characters.tres','backgrounds/'].entries()){
      const b=document.createElement('button')
      b.textContent=fn
      b.onclick=()=>{tab=i;editor()}
      files.append(b)
    }
    q('.editor').insertBefore(files,code)
  }
  function setField(key,val){
    state.values[key]=val
    for(const other of root.querySelectorAll('[data-field="'+key+'"]')){
      if(other.value!==val)other.value=val
      if(other.tagName==='SELECT')other.previousElementSibling.textContent=val
      fit(other)
    }
  }
  function edit(key,val){
    setField(key,val)
    // Keep the edited field effective and show any required companion values in the code.
    for(const rule of e.requires||[]){
      if(!rule.keys.includes(key))continue
      if(Object.entries(rule.when||{}).some(([k,v])=>state.values[k]!==v))continue
      for(const [k,v] of Object.entries(rule.set))setField(k,v)
    }
    state.steps=e.seek?.[key]?e.seek[key].map(decision=>typeof decision?.link==='string'?{link:fill(decision.link,state.values,e.inputs)}:decision):
      e.listen?[0]:key==='reply'?[0]:key==='last'?[0,0]:
      e.code.startsWith('menu:')&&['a','b'].includes(key)?[key==='a'?0:1]:[]
    activateAudio()
    if(e.variants&&key===e.switch)editor()
    run(key)
  }
  function field(key){
    const rule=e.inputs[key], options=Array.isArray(rule)
    const el=document.createElement(options?'select':'input')
    el.dataset.field=key
    el.setAttribute('aria-label',e.titles?.[key]||titles[key]||key)
    if(options){
      for(const val of rule)el.add(new Option(labelFor(e,key,val),val))
      el.onchange=()=>edit(key,el.value)
    }else{
      el.className='edit'
      el.spellcheck=false
      el.maxLength=95
      el.oninput=()=>edit(key,el.value)
      el.onkeydown=ev=>{if(ev.key==='Enter')el.blur()}
    }
    el.value=state.values[key]
    fit(el)
    if(!options)return el
    const wrap=document.createElement('span'), v=document.createElement('span')
    wrap.className='pick'
    v.textContent=el.value
    v.setAttribute('aria-hidden','true')
    wrap.append(v,el)
    wrap.insertAdjacentHTML('beforeend',icon('down'))
    return wrap
  }
  function editor(){
    code.replaceChildren()
    source=e.code
    file.textContent=e.file||'script.rds'
    if(e.files){
      const buttons=root.querySelectorAll('.files button')
      buttons.forEach((b,i)=>b.setAttribute('aria-pressed',String(i===tab)))
      file.textContent=buttons[tab].textContent
      source=['label start:\n    '+source.replaceAll('\n','\n    '),'Alias          guide\nDisplay Name   %name%','game/assets/backgrounds/\n    %bg%.png'][tab]
    }
    if(e.catalog&&!e.files){
      const groups={presentation:'Presentation',new_game:'New Game',profile:'Profile',constants:'Constants',playback:e.listen?'Audio':'Reading'}
      const labels={display_name:'Display Name',image_tag:'Image Tag',name_color:'Name Color',dialogue_mode:'Dialogue Mode',voice_tag:'Voice Tag',inherit_settings_from:'Inherit Settings From',use_parent_name:'Use Parent Name'}
      for(const [alias,fields] of Object.entries(e.catalog)){
        const group=groups[alias]
        const block=document.createElement('div')
        block.className='catalog'
        const caption=document.createElement('strong')
        caption.textContent=alias==='playback'||alias==='presentation'?'config.tres · '+group:group?'state.tres · '+group:'characters.tres · '+alias
        block.append(caption)
        let overrides=false
        for(const [key,val] of Object.entries(fields)){
          if(!group&&!labels[key]&&!overrides){
            const heading=document.createElement('div')
            heading.textContent='Dialogue Style Overrides'
            block.append(heading)
            overrides=true
          }
          const row=document.createElement('div')
          const name=document.createElement('span')
          name.textContent=key==='stage_layers'?'Stage Layers':key==='side_image_only_not_showing'?'Side Image Only Not Showing':group?key:(labels[key]||key)
          row.append(name)
          const value=key==='dialogue_mode'?['Dialogue','NVL'][val]:typeof val==='object'?JSON.stringify(val):String(val)
          row.append(value.match(/^%\w+%$/)?field(value.slice(1,-1)):value)
          block.append(row)
        }
        code.append(block)
      }
    }
    for(const [i,line] of source.split('\n').entries()){
      const row=document.createElement('div'), text=document.createElement('span')
      row.className='line'
      row.dataset.line=i+1
      text.className='code'
      tokens(text,line,field)
      row.append(text)
      code.append(row)
    }
    if(e.variants)root.querySelector('.variants')?.querySelectorAll('button').forEach(btn=>btn.setAttribute('aria-pressed',String(btn.value===state.values[e.switch])))
  }
  if(e.variants){
    const rail=document.createElement('div')
    rail.className='variants'
    for(const value of e.inputs[e.switch]){
      const b=document.createElement('button')
      b.value=value
      b.textContent=labelFor(e,e.switch,value)
      b.onclick=()=>edit(e.switch,value)
      rail.append(b)
    }
    part.insertBefore(rail,root)
  }
  function follow(link,origin){
    const overlay=e.panels?.[link]
    if(!overlay){advance({link});return}
    const text=document.createElement('p'), back=document.createElement('button')
    text.textContent=overlay
    back.textContent=link.startsWith('showmenu:')?'Return':'Close'
    choices.replaceChildren(text,back)
    choices.hidden=false
    step.inert=box.inert=true
    back.onclick=()=>{
      choices.hidden=true
      step.inert=box.inert=false
      origin.focus({preventScroll:true})
    }
    back.focus({preventScroll:true})
  }
  function draw(frame){
    stop()
    if(frame.atlas)return
    blocking=!!frame.turn.blocking
    box.style.visibility=blocking?'hidden':''
    step.inert=box.inert=false
    stage.classList.toggle('garden',frame.bg==='bg garden')
    stage.classList.toggle('lower-toolbar',!!frame.lower_toolbar)
    surface.dataset.face=frame.face
    surface.dataset.at=frame.at
    surface.dataset.bg=frame.bg
    choices.classList.toggle('native-targets',!!frame.targets)
    choices.dataset.actor=!frame.targets&&frame.face&&!frame.extras.length?frame.at:''
    q('.name').hidden=!frame.who||frame.other.length>0
    q('.name').textContent=frame.who
    q('.name').style.color=frame.ink||''
    q('.cue').innerHTML=icon('down')
    box.hidden=frame.pause&&(!frame.window||frame.window==='none')
    step.disabled=frame.pause&&frame.hard
    box.classList.toggle('nvl',frame.window==='nvl')
    const focused=Array.from(choices.children).indexOf(document.activeElement)
    const still=frame.panel&&!frame.panel.gesture&&!frame.entry&&!('play' in frame.panel)&&!frame.targets
    q('.replay').hidden=!!still
    step.hidden=!!still||!!frame.entry||frame.choices.length>0||frame.input!=null
    choices.hidden=!!still||!step.hidden
    choices.replaceChildren()
    choices.classList.toggle('native-entry',!!frame.entry)
    if(frame.entry){
      const {x,y,w,h,name,text,placeholder}=frame.entry
      const editor=document.createElement('input')
      Object.assign(editor.style,{left:x/1024*100+'%',top:y/614*100+'%',width:w/1024*100+'%',height:h/614*100+'%'})
      editor.setAttribute('aria-label',name)
      editor.autocomplete='off'
      editor.spellcheck=false
      editor.enterKeyHint='done'
      editor.placeholder=placeholder
      editor.value=text
      const stamp=ticket
      const send=submit=>{
        if(disposed||stamp!==ticket)return
        const previous=receive
        // The native LineEdit briefly claims keyboard focus to process
        // the edit. Keep the browser caret in this field between keys.
        const active=document.activeElement===editor
        let {selectionStart:start,selectionEnd:end,selectionDirection:direction}=editor
        receive=result=>{
          if(result.text==null||result.text===editor.value)return
          editor.value=result.text
          start=end=[...result.text].slice(0,result.caret).join('').length
          direction='none'
        }
        try{callback(JSON.stringify({id:e.id,ticket,editControl:editor.value,submit}))}
        finally{receive=previous}
        if(active&&editor.isConnected){
          if(document.activeElement!==editor)editor.focus({preventScroll:true})
          editor.setSelectionRange(start,end,direction)
        }
      }
      editor.oninput=ev=>{if(!ev.isComposing)send(false)}
      editor.oncompositionend=()=>send(false)
      editor.onkeydown=ev=>{
        if(ev.isComposing)return
        if(ev.key==='Enter'){
          ev.preventDefault()
          send(true)
        }else if((ev.key==='Home'||ev.key==='End')&&!ev.metaKey&&!ev.altKey&&!ev.ctrlKey){
          // Keep line navigation inside this control on browsers that
          // otherwise scroll the entire chapter on Home and End.
          ev.preventDefault()
          const pos=ev.key==='Home'?0:editor.value.length
          const anchor=ev.shiftKey?(editor.selectionDirection==='backward'?editor.selectionEnd:editor.selectionStart):pos
          editor.setSelectionRange(Math.min(pos,anchor),Math.max(pos,anchor),pos<anchor?'backward':'forward')
        }
      }
      choices.append(editor)
    }
    if(frame.input!=null){
      const form=document.createElement('form')
      form.innerHTML='<label><span></span></label><button>Done</button>'
      form.querySelector('span').textContent=frame.text
      const {mask,multiline,copypaste}=frame.request
      const name=document.createElement(multiline?'textarea':'input')
      form.querySelector('label').append(name)
      name.maxLength=20
      name.autocomplete='off'
      if(mask)name.type='password'
      if(multiline){
        name.rows=2
        name.onkeydown=ev=>{
          if(ev.key==='Enter'&&!ev.shiftKey&&!ev.isComposing){ev.preventDefault();form.requestSubmit()}
        }
      }
      if(!copypaste){
        for(const type of ['copy','cut','paste','drop','dragstart','contextmenu'])
          name.addEventListener(type,ev=>ev.preventDefault())
      }
      name.value=frame.input
      const type=()=>{
        const previous=receive
        receive=({value,caret})=>{
          if(name.value===value)return
          name.value=value
          const offset=[...value].slice(0,caret).join('').length
          name.setSelectionRange(offset,offset)
        }
        try{callback(JSON.stringify({id:e.id,ticket,typing:name.value.replace(/[[{]/g,'').slice(0,20)}))}
        finally{receive=previous}
      }
      name.oninput=ev=>{if(!ev.isComposing)type()}
      name.oncompositionend=type
      form.onsubmit=ev=>{ev.preventDefault();advance(name.value)}
      choices.append(form)
    }
    function caption(words){
      const text=document.createElement('p')
      text.textContent=words
      choices.append(text)
    }
    if(frame.choices.length&&frame.text)caption(frame.text)
    frame.choices.forEach((name,i)=>{
      if(frame.roles?.[i]==='caption'){
        if(name)caption(name)
        return
      }
      const b=document.createElement('button')
      b.textContent=name
      b.disabled=frame.roles?.[i]==='disabled'
      if(frame.checked?.[i]!=null)b.setAttribute('aria-pressed',String(frame.checked[i]))
      if(frame.targets){
        // Match the native hit areas at every canvas scale. Keep the actual
        // captions in the DOM for keyboard access and screen readers.
        const [x,y,w,h]=frame.targets[i]
        Object.assign(b.style,{left:x*100+'%',top:y*100+'%',width:w*100+'%',height:h*100+'%'})
      }
      b.onclick=()=>{activateAudio();advance(i)}
      choices.append(b)
      if(frame.targets&&i===focused&&!b.disabled)b.focus({preventScroll:true})
    })
    for(const b of history.children)b.disabled=!({save:true,load:frame.saved,back:frame.back,forward:frame.forward})[b.dataset.step]
    if(frame.timed){
      const send=read=>callback(JSON.stringify({read,id:e.id,ticket}))
      action=reading(q('.say'),frame,q('.cue'),send,advance)
      captions.set(e.id,(stamp,data)=>{if(stamp===ticket)action?.update?.(data)})
    }else lettering(q('.say'),frame,e.links?follow:null)
    if(e.cue){
      const fixed=state.values.position==='fixed'
      q('.cue').hidden=!fixed
      q('.cue').innerHTML='<i class="square"></i>'
      if(!fixed)q('.say').insertAdjacentHTML('beforeend',(state.values.position==='nestled'?' ':'&nbsp;')+'<i class="square"></i>')
    }
    if(e.context){
      const use=state.values.meaning==='shop_sign'?'A sign in the window':'A command on a book cover'
      hint.textContent=use+' · Open → '+frame.text.replace(/^\{#[^}]*\}/,'')
      q('.say').lang=state.values.locale.replace('_','-')
    }
    if(phase&&frame.phase){
      const g=phase.getContext('2d')
      g.clearRect(0,0,phase.width,phase.height)
      const {original,filtered}=frame.phase
      const plot=(values,color,dash,width)=>{
        g.strokeStyle=color
        g.lineWidth=width
        g.setLineDash(dash)
        g.beginPath()
        values.forEach((v,i)=>g.lineTo(i*phase.width/(values.length-1),77-66*v))
        g.stroke()
      }
      const style=getComputedStyle(phase)
      plot([0,0],style.color,[],1)
      plot(filtered,style.getPropertyValue('--link'),[],5)
      plot(original,style.color,[6,9],4)
      const k=original.indexOf(Math.max(...original))
      phase.setAttribute('role','img')
      phase.setAttribute('aria-label','At the first input peak of 1, the output is '+filtered[k].toFixed(2)+'. Both peaks have amplitude 1.')
    }
    if(e.speech){
      let line=part.querySelector('.spoken')
      if(!line){
        line=document.createElement('p')
        line.className='spoken log'
        line.innerHTML='<strong>Self-voicing</strong> <span aria-live="polite"></span>'
        root.after(line)
      }
      line.lastChild.textContent=frame.spoken
    }
    if(e.log){
      let log=part.querySelector('.log')
      if(!log){log=document.createElement('ol');log.className='log';root.after(log)}
      log.replaceChildren()
      for(const entry of frame.history){const li=document.createElement('li');li.textContent=entry;log.append(li)}
      if(!log.children.length)log.textContent='History is empty.'
    }
    if(frame.auto_delay>0||frame.pause&&(frame.seconds>0||frame.timeout)){
      let start,remaining=(frame.auto_delay||frame.seconds)*1000
      const observer=new IntersectionObserver(([entry])=>{
        if(entry.isIntersecting){
          start=performance.now()
          timer=setTimeout(()=>advance(frame.timeout?'timeout':0),remaining)
        }else if(start!=null){
          clearTimeout(timer)
          remaining=Math.max(0,remaining-(performance.now()-start))
          start=null
        }
      })
      observer.observe(stage)
      action={stop:()=>observer.disconnect()}
    }
    if(e.switch)hint.textContent=e.tips?.[state.values[e.switch]]||initialHint
    if(frame.report)hint.textContent=frame.report
    if(frame.choices.length&&!e.hint&&!frame.report)hint.textContent='Choose a reply in the picture. Replay returns to the choice.'
  }
  function run(key){
    stop()
    if(key==='replay')state.steps=[]
    if(e.listen&&!state.steps.length&&audible===e.id)audible=null
    const expected=++revision
    engine().then(()=>{
      if(disposed||expected!==revision)return
      receive=frame=>{
        if(disposed||expected!==revision)return
        if(frame.error){
          if(key==='step')state.steps.pop()
          live.textContent='Last valid scene'
          hint.textContent=frame.error
          return
        }
        if(frame.done){
          if(!state.steps.length){live.textContent='Finished';return}
          queueMicrotask(()=>run('replay'))
          return
        }
        live.textContent='Live · Godot'
        hint.textContent=initialHint
        draw(frame)
        if(e.listen&&e.afterEdit?.[key]){
          timer=setTimeout(()=>{if(audible===e.id&&!disposed)advance()},e.afterEdit[key]*1000)
        }
        if(key==='reset'&&!frame.report)hint.textContent='Original values restored.'
      }
      ticket=++serial
      // Keep a first frame below the fold. An edit, replay or navigation
      // cancels the pending start through the same cleanup as a timed line.
      const continuous=e.inspect==='temporal'
      const park=continuous||key==='initial'&&(e.inspect==='motion'||e.inspect==='keyframes'||e.track!=null)
      callback(JSON.stringify({id:e.id,ticket,...state,park,step:key==='step',listen:e.listen&&audible===e.id&&state.steps.length>0}))
      if(park){
        const observer=new IntersectionObserver(([entry])=>{
          if(disposed||revision!==expected)return
          const visible=entry.intersectionRatio>=(continuous?0.01:0.45)
          if(!continuous){
            if(!visible)return
            observer.disconnect()
          }
          callback(JSON.stringify({id:e.id,ticket,startMotion:visible}))
        },{threshold:continuous?0.01:0.45})
        observer.observe(surface)
        action={stop:()=>observer.disconnect()}
      }
    }).catch(error=>{console.error(error);live.textContent='Preview unavailable';hint.textContent='Enable WebGL 2 and reload to try this scene.'})
  }
  root.illustrate=fields=>{
    // Only change the options needed for this reference entry. Keep edits
    // to the dialogue and every other example on the page.
    Object.assign(state.values,fields)
    editor()
    run('replay')
  }
  q('.reset').onclick=()=>{tab=0;state.steps=[];state.values=initial(e);editor();run('reset')}
  q('.replay').onclick=()=>run('replay')
  q('.expand').onclick=()=>zoom(stage,!expanded)
  step.onclick=ev=>{
    if(!callback||action?.consume?.())return
    if(e.inspect==='environment'&&ev.detail){
      const rect=stage.getBoundingClientRect()
      const x=(ev.clientX-rect.left)*1024/rect.width,y=(ev.clientY-rect.top)*614/rect.height
      let consumed=false
      const previous=receive
      receive=result=>{consumed=result.handled}
      try{callback(JSON.stringify({id:e.id,ticket,environmentPress:true,x,y}))}
      finally{receive=previous}
      if(consumed)return
    }
    if(blocking&&e.inspect==='transition'&&state.steps.length){
      state.steps[state.steps.length-1]='interrupt'
      run('interrupt')
      return
    }
    activateAudio()
    advance()
  }
  if(e.inspect==='world'){
    const look=(x,y)=>callback?.(JSON.stringify({id:e.id,ticket,pan:'look',x,y}))
    stage.onpointermove=ev=>{
      const area=stage.getBoundingClientRect()
      look((ev.clientX-area.left)*2/area.width-1,(ev.clientY-area.top)*2/area.height-1)
    }
    stage.onpointerleave=stage.onpointercancel=()=>look(0,0)
    stage.onpointerup=ev=>{if(ev.pointerType==='touch')look(0,0)}
  }
  if(e.atlas||e.panel?.gesture){
    const send=(pan,point)=>callback?.(JSON.stringify({id:e.id,ticket,pan,...point}))
    const point=ev=>{
      const bounds=step.getBoundingClientRect()
      return {x:(ev.clientX-bounds.left)*1024/bounds.width,y:(ev.clientY-bounds.top)*614/bounds.height}
    }
    let grip=null,barPress=false
    const keys=e.panel?.gesture
    step.setAttribute('aria-label',keys?e.hint:e.hint+' Use arrow keys to move around the map.')
    step.classList.add('map-input')
    if(e.atlas)q('.hud').style.marginRight='3.91%'
    step.onpointerdown=ev=>{
      if(!ev.isPrimary||ev.button!==0)return
      const pos=point(ev)
      barPress=pos.x>=984||pos.y>=574
      if(!keys&&!barPress)return
      step.setPointerCapture(ev.pointerId)
      grip=ev.pointerId
      send('down',pos)
    }
    step.onpointermove=ev=>{
      if(grip===ev.pointerId)send('move',point(ev))
      else if(e.panel?.hover&&ev.isPrimary&&ev.pointerType!=='touch')send('hover',point(ev))
    }
    step.onpointerup=step.onpointercancel=ev=>{
      if(grip!==ev.pointerId)return
      grip=null
      send(keys&&ev.type==='pointercancel'?'cancel':'up',point(ev))
    }
    step.onclick=ev=>{
      // A captured scrollbar drag can finish over the map and fire a click.
      if(keys||!e.inputs.direction||(ev.detail&&barPress))return
      const pos=point(ev)
      if(!ev.detail||(pos.x<984&&pos.y<574))send('step')
    }
    step.onkeydown=ev=>{
      if(keys&&ev.key==='Escape'&&grip!==null){
        ev.preventDefault()
        step.releasePointerCapture(grip)
        grip=null
        send('cancel')
      }else if(keys?keys.includes(ev.key):ev.key.startsWith('Arrow')){
        ev.preventDefault()
        if(grip===null)send(ev.key)
      }
    }
  }
  q('.copy').onclick=async()=>{
    try{await navigator.clipboard.writeText(fill(source,state.values,e.inputs));hint.textContent='Copied with your edits.'}
    catch{hint.textContent='Copy is unavailable in this browser.'}
  }
  editor()
  box.hidden=choices.hidden=true
  hint.textContent=initialHint
  if(index===0)queueMicrotask(()=>run('initial'))
  else run('initial')
}
