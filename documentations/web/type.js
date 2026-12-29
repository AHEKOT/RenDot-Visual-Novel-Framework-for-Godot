// Render the player's dialogue payload with accessible browser text.
export function lettering(root,frame,follow){
  root.replaceChildren()
  let target=root
  if(frame.other.length){
    for(const [who,text] of [...frame.other,[frame.who,frame.text]]){
      const row=document.createElement('span')
      row.className=root.children.length?'reply-line':'together'
      lettering(row,{text,other:[]},follow)
      if(who){
        const speaker=document.createElement('strong')
        speaker.textContent=who+' · '
        row.prepend(speaker)
      }
      root.append(row)
    }
    return
  }
  const parts=frame.text.replaceAll('{{','\u0004')
    .replace(/([^{}\n])\{(a?rt)\}/gu,'{rb}$1{/rb}{$2}')
    .replace(/【([^【】{}｜|\n]+)[｜|]([^【】{}\n]+)】/g,'{rb}$1{/rb}{rt}$2{/rt}')
    .split(/(\{[^}]*\})/g)
  for(const part of parts){
    if(!part)continue
    if(!part.startsWith('{')){target.append(document.createTextNode(part.replaceAll('\u0004','{')));continue}
    if(part.startsWith('{/')){
      if(target!==root)target=target.nodeName==='RT'?target.parentNode.parentNode:target.parentNode
      continue
    }
    const [k,arg]=part.slice(1,-1).split('=')
    if(k.startsWith('#'))continue
    if(k==='a'&&follow){
      const external=arg.startsWith('https://')
      const link=document.createElement(external?'a':'button')
      if(external){
        link.href=arg
        link.target='_blank'
        link.rel='noopener noreferrer'
      }else{
        link.type='button'
        link.onclick=()=>follow(arg,link)
      }
      target.append(link)
      target=link
      continue
    }
    if(k==='image'){
      const el=new Image()
      el.alt='illustrated book'
      el.src='assets/books.png'
      target.append(el)
      continue
    }
    if(k==='space'){const space=document.createElement('span');space.style.marginInlineEnd=arg+'px';target.append(space);continue}
    if(k==='vspace'){const gap=document.createElement('span');gap.style.cssText='display:block;height:'+arg+'px';target.append(gap);continue}
    const el=document.createElement(({b:'b',i:'i',u:'u',s:'s',rt:'rt',art:'rt',rb:'ruby'})[k]||'span')
    if(k==='color')el.style.color=arg
    if(k==='outlinecolor')el.style.webkitTextStroke='.7px '+arg
    if(k==='alpha'){
      const base=Number(target.closest('[data-alpha]')?.dataset.alpha??1)
      const opacity=arg.startsWith('*')?base*Number(arg.slice(1)):/^[+-]/.test(arg)?base+Number(arg):Number(arg)
      el.dataset.alpha=Math.max(0,Math.min(1,opacity))
      el.style.color='rgb(from currentColor r g b / '+el.dataset.alpha+')'
    }
    if(k==='size')el.style.fontSize=arg.startsWith('*')?arg.slice(1)+'em':arg.startsWith('+')||arg.startsWith('-')?'calc(1em + '+arg+'px)':arg+'px'
    if(k==='font')el.style.fontFamily=arg.startsWith('DM')?'DM':'Lora'
    if(k==='plain'){el.style.fontWeight='400';el.style.fontStyle='normal';el.style.textDecoration='none'}
    if(k==='k')el.style.letterSpacing=arg+'px'
    if(k.startsWith('feature:'))el.style.fontFeatureSettings='"'+k.split(':')[1]+'" '+arg
    if(k==='axis:weight')el.style.fontWeight=arg
    if(k===''){el.style.fontWeight='bold';el.style.color='#944416'}
    if(k==='art')el.style.color='#91401d'
    if((k==='rt'||k==='art')&&target.lastChild?.nodeName==='RUBY'){
      target.lastChild.append(el)
      target=el
      continue
    }
    target.append(el)
    target=el
  }
}

// Start the native clock when the passage comes into view, including on a
// long page where a timed line can be several screens below the heading.
export function reading(root,frame,cue,send,advance){
  const letters=Array.from(frame.text)
  const line=document.createTextNode(''),marker=document.createElement('span')
  root.replaceChildren(line,marker)
  if(frame.reserve){
    const reserve=document.createElement('span')
    reserve.style.visibility='hidden'
    reserve.textContent=frame.reserve
    root.append(reserve)
  }
  let done=false,stopped=false
  cue.hidden=true
  const observer=new IntersectionObserver(([entry])=>{
    if(!done&&!stopped)send(entry.isIntersecting)
  })
  observer.observe(root.closest('.box'))
  return {
    update([count,prompt,complete,auto]){
      line.data=letters.slice(0,count).join('')
      marker.className=prompt&&prompt!=='…'?'square '+prompt:''
      marker.textContent=prompt==='…'?' …':''
      cue.hidden=!complete||!!prompt||auto
      done=complete
      if(auto)queueMicrotask(()=>{if(!stopped)advance()})
    },
    consume(){
      if(done)return false
      send('click')
      return true
    },
    stop(){
      stopped=true
      observer.disconnect()
      if(!done)send(false)
    }
  }
}

