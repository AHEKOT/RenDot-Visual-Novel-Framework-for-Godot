// Let the initial style and font requests finish before loading the reader's
// dependency graph. The local preview server accepts only a small burst.
const book=await (await fetch('book.json')).json()
const [{scene,closeZoom,dispose},{guide,node,link},{directory},{catalog,address,renderReference}]=await Promise.all([
  import('./scene.js'),import('./workshop.js'),import('./lookup.js'),import('./reference.js')
])
// The complete call inventory also records conversion contracts. Open these
// under Import, keeping the original entry and parameter links addressable.
const contracts=book['data/services'].examples
const migration=contracts.findIndex(e=>e.migration)
const imported=book['import/lookup'].examples
const appendix=imported.length
imported.push({...contracts[migration],migration:null})
contracts[migration].migration='#import/lookup?example='+appendix
const routes=Object.keys(book)
const groups=new Map(), links=new Map()
const nav=$('#nav'), finder=$('#finder'), query=$('#query')
const typeset=text=>text.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replace(/\x60([^\x60]+)\x60/g,'<code>$1</code>')
const display=(el,text)=>{el.innerHTML=typeset(text)}
for(const el of $$('[data-icon]'))el.innerHTML=icon(el.dataset.icon)
if(!navigator.platform.includes('Mac'))$('kbd').textContent='Ctrl K'

function day(night){
  document.documentElement.classList.toggle('dark',night)
  $('#theme').innerHTML=icon(night?'sun':'moon')
  $('#theme').title=night?'Switch to light theme':'Switch to dark theme'
  $('#theme').setAttribute('aria-label',$('#theme').title)
}
day(localStorage.getItem('rd-theme')==='night')
$('#theme').onclick=()=>{
  const dark=!document.documentElement.classList.contains('dark')
  day(dark)
  localStorage.setItem('rd-theme',dark?'night':'day')
}

function drawer(open){
  document.body.classList.toggle('opened',open)
  $('#scrim').hidden=!open
  $('#hamburger').innerHTML=icon(open?'x':'menu')
  $('#hamburger').setAttribute('aria-expanded',String(open))
}
drawer(false)
$('#hamburger').onclick=()=>drawer(!document.body.classList.contains('opened'))
$('#scrim').onclick=()=>drawer(false)
matchMedia('(min-width:981px)').onchange=()=>drawer(false)
for(const [route,page] of Object.entries(book)){
  if(!groups.has(page.chapter)){
    const section=document.createElement('section')
    const id='chapter'+groups.size
    section.innerHTML='<button class="group" aria-expanded="false" aria-controls="'+id+'">'+icon(page.icon)+page.chapter+icon('down')+'</button><div class="sub" hidden id="'+id+'"></div>'
    nav.append(section)
    const group=section.lastChild
    section.firstChild.onclick=()=>{
      group.hidden=!group.hidden
      section.firstChild.setAttribute('aria-expanded',String(!group.hidden))
    }
    groups.set(page.chapter,group)
  }
  const a=document.createElement('a')
  a.href='#'+route
  a.textContent=page.title
  a.onclick=()=>drawer(false)
  groups.get(page.chapter).append(a)
  links.set(route,a)
}

const index=catalog(book)
const redirects=new Map()
for(const [id,p] of Object.entries(book)){
  for(const [old,i] of Object.entries(p.aliases||{}))redirects.set(old,address(id,i))
}
let selected=0
function search(){
  const hits=$('#hits')
  hits.replaceChildren()
  for(const result of index.matches(query.value).slice(0,query.value.trim()?120:routes.length)){
    const a=document.createElement('a')
    a.href=result.href
    const label=document.createElement(result.code?'code':'span'), trail=document.createElement('small')
    label.textContent=result.text
    trail.textContent=result.where
    a.append(label,trail)
    a.onclick=()=>finder.close()
    hits.append(a)
  }
  if(!hits.childElementCount)hits.innerHTML='<p>No matching lessons. Try a command or file name.</p>'
  selected=0
  hits.firstElementChild.classList.add('chosen')
  finder.scrollTop=0
}
$('#find').onclick=()=>{finder.showModal();query.value='';search();query.focus()}
$('#dismiss').onclick=()=>finder.close()
query.oninput=search
document.addEventListener('keydown',e=>{
  if(e.key==='Escape'){closeZoom();drawer(false)}
  if((e.ctrlKey||e.metaKey)&&e.key.toLowerCase()==='k'){
    e.preventDefault()
    closeZoom()
    $('#find').click()
  }
})
query.onkeydown=e=>{
  const hits=$$('#hits a')
  if(!hits.length)return
  if(e.key==='Enter'){
    // Closing the modal returns focus to its opener before keyup.
    e.preventDefault()
    hits[selected].click()
    return
  }
  if(!['ArrowUp','ArrowDown'].includes(e.key))return
  e.preventDefault()
  hits[selected].classList.remove('chosen')
  selected=(selected+(e.key==='ArrowUp'?-1:1)+hits.length)%hits.length
  hits[selected].classList.add('chosen')
  hits[selected].scrollIntoView({block:'nearest'})
}

function paragraph(part,copy,style=''){
  if(!copy)return
  for(const passage of copy.split('\n\n')){
    if(passage.startsWith('```gdscript\n')&&passage.endsWith('\n```')){
      const snippet=document.createElement('pre')
      snippet.className='native-code'
      const code=document.createElement('code')
      code.textContent=passage.slice(passage.indexOf('\n')+1,-4)
      snippet.append(code)
      part.append(snippet)
      continue
    }
    const text=document.createElement('p')
    text.className=style
    display(text,passage)
    part.append(text)
  }
}
function annotation(part,e){
  if(e.fieldLink){
    const link=document.createElement('a')
    link.className='argument-link'
    link.href=e.fieldLink
    link.textContent='View arguments →'
    part.append(link)
  }
  if(e.note)paragraph(part,e.note,'foot')
  if(!e.explain)return
  const list=document.createElement('dl')
  list.className='margin-notes'
  for(const [word,detail] of e.explain){
    const row=document.createElement('div')
    row.innerHTML='<dt></dt><dd></dd>'
    display(row.firstChild,word)
    display(row.lastChild,detail)
    list.append(row)
  }
  part.append(list)
}
let current,reference
const targets=new Map()
function openTarget(params){
  if(params.has('reference')&&reference){
    reference.open=true
    reference.scrollIntoView({block:'start'})
    return
  }
  const dest=params.has('example')&&targets.get(Number(params.get('example')))
  if(!dest){window.scrollTo(0,0);return}
  const {part,item,select}=dest
  select?.(item)
  const row=params.has('term')&&item.terms?.[Number(params.get('term'))]
  if(row?.[3])part.querySelector('.spread')?.illustrate?.(row[3])
  let focus=part
  if(item.kind==='guide'&&row?.[3])focus=part.querySelector('[data-row="'+Number(row[3].index)+'"]')||part
  if(item.kind==='directory'&&params.has('entry'))focus=part.querySelector('[data-entry="'+Number(params.get('entry'))+'"]')||part
  for(const prev of $$('.search-hit'))prev.classList.remove('search-hit')
  if(focus!==part||part.classList.contains('guide'))focus.classList.add('search-hit')
  focus.scrollIntoView({block:'start'})
}
function read(){
  const [candidate,options]=location.hash.slice(1).split('?')
  if(redirects.has(candidate)){
    history.replaceState(null,'',redirects.get(candidate))
    return read()
  }
  const route=Object.hasOwn(book,candidate)?candidate:routes[0]
  const params=new URLSearchParams(options)
  if(route==='data/services'&&params.get('example')===String(migration)&&params.has('section')){
    params.set('example',appendix)
    history.replaceState(null,'','#import/lookup?'+params)
    return read()
  }
  if(route===current&&!book[route].examples[0].sections)return openTarget(params)
  current=route
  reference=null
  targets.clear()
  const p=book[route], here=routes.indexOf(route)
  dispose()
  drawer(false)
  if(finder.open)finder.close()
  for(const [id,a] of links){
    a.removeAttribute('aria-current')
    a.querySelector('svg')?.remove()
    if(id===route){
      a.setAttribute('aria-current','page')
      a.insertAdjacentHTML('beforeend',icon('flag'))
      if(a.parentNode.hidden)a.parentNode.previousElementSibling.click()
    }
  }
  const bounds=links.get(route).getBoundingClientRect()
  if(bounds.top<82||bounds.bottom>innerHeight-64)nav.scrollTop+=bounds.top-innerHeight*.4
  document.title=p.title+' · RenDot'
  $('#title').textContent=p.title
  $('#trail').innerHTML='<a href="#start/welcome" aria-label="Home">'+icon('home')+'</a>'+icon('right')+'<span>'+p.chapter+'</span>'+icon('right')+'<span>'+p.title+'</span>'
  display($('#desc'),p.goal)
  const host=$('#lessons')
  host.replaceChildren()
  if(p.foreword){
    const letter=node(host,'section','lesson foreword')
    paragraph(letter,p.foreword.body)
    node(letter,'h2','',p.foreword.heading)
    const list=node(letter,'dl','features')
    for(const [label,copy,route] of p.foreword.features){
      const item=node(list,'div')
      link(node(item,'dt'),'#'+route,label)
      display(node(item,'dd'),copy)
    }
  }
  const rows=index.forPage(route)
  const contents=document.createElement('nav')
  contents.className='in-lesson'
  contents.setAttribute('aria-label','In this lesson')
  const subject=params.has('section')&&p.examples[Number(params.get('example'))]?.sections?.[Number(params.get('section'))]
  if(!subject&&(rows.length||p.examples.length>1))host.append(contents)
  function landmark(title,href){
    const a=document.createElement('a')
    a.textContent=title
    a.href=href
    contents.append(a)
  }
  const groupsShown=new Set()
  for(const [i,e] of p.examples.entries()){
    if(subject&&i!==Number(params.get('example')))continue
    if(e.group&&groupsShown.has(e.group))continue
    const part=document.createElement('section')
    part.className='lesson'
    host.append(part)
    if(e.kind==='directory'&&subject){
      targets.set(i,{part,item:e})
      directory(part,e,book,route,i,params,subject)
      continue
    }
    const heading=e.group||e.title
    if(heading)landmark(e.short||heading,address(route,i))
    if(heading){
      const h=document.createElement('h2')
      display(h,heading)
      part.append(h)
    }
    if(e.kind==='guide'){
      if(e.group)groupsShown.add(e.group)
      const items=e.group?p.examples.filter(other=>other.group===e.group):[e]
      for(const item of items){
        const entry=guide(part,item,paragraph,display)
        const target=item===e&&!e.group&&item.format!=='calls'?part:entry
        targets.set(p.examples.indexOf(item),{part:target,item})
      }
      continue
    }
    if(e.kind==='directory'){
      targets.set(i,{part,item:e})
      directory(part,e,book,route,i,params)
      continue
    }
    paragraph(part,e.instruction,'instruction')
    if(e.group){
      groupsShown.add(e.group)
      const variants=p.examples.filter(x=>x.group===e.group)
      part.insertAdjacentHTML('beforeend','<div class="variants"></div><div class="sample"></div>')
      const list=part.querySelector('.variants')
      function select(item){
        const body=part.querySelector('.sample')
        if(body.firstElementChild?.dataset.demo===item.id)return
        const next=document.createElement('div')
        next.className='sample'
        for(const b of list.children)b.setAttribute('aria-pressed',String(b.textContent===item.tab))
        // Keep the old box in the document until the new one is fully built.
        scene(next,item,i)
        const before=body.querySelector('canvas'), after=next.querySelector('canvas')
        if(before&&after)after.getContext('2d').drawImage(before,0,0)
        annotation(next,item)
        body.querySelector('.spread')?.dispose?.()
        // WebKit can clamp the scroll offset during the removal step of
        // replaceWith(). Mount the replacement before removing its sibling.
        body.after(next)
        // Flush the container units before WebKit computes the new page height.
        next.getBoundingClientRect()
        body.remove()
      }
      for(const item of variants){
        targets.set(p.examples.indexOf(item),{part,item,select})
        const b=document.createElement('button')
        b.textContent=item.tab
        b.onclick=()=>select(item)
        list.append(b)
      }
      const requested=params.has('example')&&p.examples[Number(params.get('example'))]
      select(variants.includes(requested)?requested:e)
      continue
    }
    targets.set(i,{part,item:e})
    scene(part,e,i)
    annotation(part,e)
  }
  if(p.transcript){
    const transcript=node(host,'details','transcript')
    node(transcript,'summary','','Read Dot’s dialogue')
    for(const [title,...lines] of p.transcript){
      const section=node(transcript,'section','lesson')
      node(section,'h3','',title)
      paragraph(section,'“'+lines.join(' ')+'”')
    }
  }
  if(p.intro)host.insertAdjacentHTML('beforeend','<p class="preface">'+typeset(p.intro)+'</p>')
  if(p.notes.length||p.tip){
    const box=document.createElement('div')
    box.className='explain'
    if(p.notes.length)box.innerHTML='<section class="details"><h2>How it works</h2><dl>'+p.notes.map(([word,body])=>'<div><dt><code>'+word+'</code></dt><dd>'+typeset(body)+'</dd></div>').join('')+'</dl></section>'
    if(p.tip)box.insertAdjacentHTML('beforeend','<section class="tip"><div class="tipdot" aria-hidden="true"><div class="portrait"></div></div><div class="tiptitle">'+icon('bulb')+'Dot’s tip</div><p>'+typeset(p.tip)+'</p></section>')
    host.append(box)
  }
  if(rows.length){
    landmark('Command reference','#'+route+'?reference')
    reference=renderReference(host,rows,display)
  }
  const prev=routes[here-1], next=routes[here+1]
  $('#turn').innerHTML=(prev?'<a href="#'+prev+'">'+icon('back')+'<span><small>Previous</small>'+book[prev].title+'</span></a>':'')+(next?'<a href="#'+next+'" class="next"><span><small>Next</small>'+book[next].title+'</span>'+icon('arrow')+'</a>':'')
  openTarget(params)
}
document.addEventListener('click',event=>{
  const a=event.target.closest('a[href^="#"]')
  if(a?.hash===location.hash&&!event.metaKey&&!event.ctrlKey&&!event.shiftKey){
    event.preventDefault()
    read()
  }
})
window.addEventListener('hashchange',read)
read()
