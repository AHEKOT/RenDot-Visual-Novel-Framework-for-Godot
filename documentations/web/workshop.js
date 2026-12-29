export function node(parent,tag,cls='',text=''){
  const el=document.createElement(tag)
  el.className=cls
  el.textContent=text
  parent.append(el)
  return el
}

function screenshot(part,e){
  const el=node(part,'figure','screenshot')
  const shot=node(el,'div','shot')
  const image=node(shot,'img')
  image.src='assets/'+(e.image||'editor-en.png')
  image.alt='RenDot in the Godot 4.8 editor'
  const steps=node(node(el,'figcaption'),'ol','steps')
  e.spots.forEach(([x,y,w,h,caption,instruction],i)=>{
    const area=node(shot,'span')
    area.setAttribute('aria-hidden','true')
    Object.assign(area.style,{left:x+'%',top:y+'%',width:w+'%',height:h+'%'})
    node(area,'b','',i+1)
    const step=node(steps,'li')
    node(step,'strong','',caption)
    step.append(' — '+instruction)
  })
}

export function link(parent,href,label){
  const a=node(parent,'a','',label)
  a.href=href
  return a
}

export function snippet(parent,source){
  const pre=node(parent,'pre','example-code')
  node(pre,'code','',source)
}

export function conversion(parent,source,result,outcome){
  const pair=node(parent,'div','conversion')
  for(const [caption,code] of [['Source project',source],['In RenDot',result]]){
    const figure=node(pair,'figure')
    node(figure,'figcaption','',caption)
    snippet(figure,code)
  }
  node(parent,'p','',outcome)
}

function destinations(parent,e){
  if(!e.nativeLink&&!e.optionsLink&&!e.fieldLink)return
  const links=node(parent,'div','destinations')
  if(e.nativeLink)link(links,...e.nativeLink)
  if(e.optionsLink)link(links,e.optionsLink,'Source signature')
  if(e.fieldLink)link(links,e.fieldLink,'Arguments and defaults')
}

function aliases(parent,e){
  node(parent,'p','',e.code)
  const list=node(parent,'dl','examples aliases')
  for(const [i,[alias,target,note,href,title,options]] of e.rows.entries()){
    const row=node(list,'div')
    row.dataset.row=i
    const source=node(row,'dt')
    node(link(source,options,''),'code','',alias)
    const result=node(row,'dd')
    node(link(result,href,''),'code','',target)
    if(note)node(result,'p','',note)
    link(result,href,title+' →')
  }
}

function outcomes(parent,e,display){
  const many=e.terms.length>1
  if(e.context)display(node(parent,'p'),e.context)
  if(!many&&e.terms[0][1]!==e.context)display(node(parent,'p'),e.terms[0][1])
  const code=e.code
  const perRow=e.rows.every(row=>row[2])
  if(code&&code!==e.title&&(!perRow||e.format==='request')&&e.format!=='syntax')snippet(parent,code)
  const list=node(parent,'dl','examples')
  for(const [i,[label,answer,expression]] of e.rows.entries()){
    const row=node(list,'div')
    row.dataset.row=i
    const key=node(row,'dt')
    if(expression&&expression!==label){
      if(!expression.includes(label)||e.format==='request')node(key,'span','',label)
      node(key,'code','',expression)
    }else if(expression||e.format==='syntax')node(key,'code','',label)
    else key.textContent=label
    display(node(row,'dd'),answer)
  }
  destinations(parent,e)
}

// Every outcome is on the page. A search hit points at the row it describes.
export function guide(part,e,paragraph,display){
  const group=e.group
  const migration=e.format==='migration'
  const entry=node(part,'div','guide'+(migration?' migration':''))
  entry.dataset.demo=e.id
  if(group&&!migration)node(entry,'h3','',e.title)
  if(e.instruction)paragraph(entry,e.instruction)
  if(e.sample)conversion(entry,e.sample,e.result,e.outcome)
  if(e.format==='editor'){
    screenshot(entry,e)
  }else if(migration){
    const row=node(entry,'div','mapping')
    const source=node(row,'div'), target=node(row,'div')
    node(source,'code','',e.code)
    display(node(source,'p'),e.terms[0][1])
    display(node(target,'p'),e.destination)
    destinations(target,e)
  }else if(e.format==='steps'){
    snippet(entry,e.code)
    const steps=node(entry,'ol','steps')
    for(const step of e.steps)display(node(steps,'li'),step)
  }else if(e.format==='calls'){
    aliases(entry,e)
  }else{
    outcomes(entry,e,display)
  }
  if(e.note)paragraph(entry,e.note,'foot')
  return entry
}
