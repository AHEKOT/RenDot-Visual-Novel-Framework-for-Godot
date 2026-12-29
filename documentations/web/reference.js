import {fieldName} from './lookup.js'

// A reference row belongs to a runnable example. Links may also select a
// particular field in that example, such as the paragraph form of a wait.
const lower=value=>String(value).toLowerCase()
export const address=(route,i,row)=>'#'+route+'?example='+i+(row==null?'':'&term='+row)

export function catalog(book){
  const pages=[], rows=[], entries=[]
  for(const [route,p] of Object.entries(book)){
    const own=[]
    const demos=p.examples.map((e,i)=>{
      for(const [s,group] of (e.migration?[]:e.sections||[]).entries()){
        const scope=group.path?group.title.split(' · ')[0].split('/').pop().replace(/\.gd(shader)?$/,''):''
        for(const [j,item] of group.items.entries()){
          const href=address(route,i)+'&section='+s+'&entry='+j
          const names=[item.name]
          if(item.qualified)names.push(item.qualified)
          if(scope){
            names.push(scope+'.'+item.name)
            const stem=group.path.split('/').pop().split('.')[0]
            names.push(stem+'.'+item.name,stem.replaceAll('_','')+'.'+item.name)
          }
          if(item.context)names.push(item.context+'.'+item.name)
          const where=p.title+' · '+(item.context||group.title)
          const keys=item.fields.map(fieldName)
          entries.push({source:route==='import/lookup',names:names.map(lower),label:names[1]||item.name,where,href,keys,fields:keys.map(lower),
            path:lower(group.title),text:lower(item.sig||'')})
        }
      }
      for(const [n,[syntax,description,keywords='',fields]] of (e.terms||[]).entries()){
        const entry={guide:e.kind==='guide',syntax,description,keywords,fields,route,section:e.group||e.title||p.title,
          label:e.tab||e.title||p.title,href:address(route,i,n)}
        own.push(entry)
        rows.push(entry)
      }
      return {
        code:lower([e.code,e.top,...Object.values(e.inputs),JSON.stringify(e.labels||{})].join(' ')),
        body:lower(JSON.stringify([e.title,e.group,e.tab,e.instruction,e.note,e.hint,e.steps,e.explain,e.rows,e.destination,e.sample,e.result,e.outcome])),
        href:address(route,i)
      }
    })
    pages.push({route,own,demos,title:lower(p.title),body:lower(JSON.stringify([route,p.chapter,p.goal,p.notes,p.intro,p.foreword,p.transcript]))})
  }

  function matches(input){
    const needle=lower(input.trim())
    const list=[]
    for(const {route,own,demos,title,body} of pages){
      const page=book[route]
      let score=!needle?1:title===needle?12:title.startsWith(needle)?8:title.includes(needle)?7:0
      let href='#'+route
      if(needle){
        for(const row of own){
          const syntax=lower(row.syntax)
          const tokens=lower(row.keywords).split(/\s+/)
          const priority=syntax===needle?14:syntax.startsWith(needle)||syntax.startsWith('{'+needle)?11:
            tokens.includes(needle)?10:syntax.includes(needle)?9:lower(row.keywords).includes(needle)?6:0
          if(priority)list.push({text:row.syntax,where:page.title,code:true,href:row.href,score:priority})
        }
        if(!score){
          const target=demos.find(d=>d.code.includes(needle))||demos.find(d=>d.body.includes(needle))
          if(target){score=target.code.includes(needle)?4:3;href=target.href}
          else if(body.includes(needle)||own.some(row=>lower(row.description).includes(needle)))score=2
        }
      }
      if(score)list.push({text:page.title,where:page.chapter,score,href})
    }
    if(needle){
      const term=needle.replace(/\s+/g,'.').replace(/\(\)$/,'')
      for(const row of entries){
        const exact=row.names.includes(term)
        const stem=row.names.find(name=>term.startsWith(name+'.'))
        let field=stem?row.fields.indexOf(term.slice(stem.length+1)):-1
        let score=exact?(row.source&&term.includes('.')&&!term.startsWith('renpy.')?17:13):field>=0?(row.source?17:16):row.names.some(n=>n.startsWith(term))?8:
          row.names.some(n=>n.includes(term))?6:0
        if(!score){
          field=row.fields.indexOf(term)
          if(field>=0)score=7
          else if(row.path.includes(needle)||row.text.includes(needle))score=2
        }
        if(!score)continue
        list.push({text:row.label+(field>=0?' · '+row.keys[field]:''),where:row.where,code:true,
          href:row.href+(field>=0?'&field='+field:''),score})
      }
    }
    return list.sort((a,b)=>b.score-a.score)
  }
  function forPage(route){
    const page=book[route]
    const own=pages.find(x=>x.route===route).own.filter(r=>!r.guide)
    if(!page.includeTags)return own
    return [...own,...rows.filter(r=>r.route!==route&&book[r.route].chapter===page.chapter&&/^(?:\{|【)/.test(r.syntax))]
  }
  return {matches,forPage}
}

export function renderReference(host,rows,display){
  const details=document.createElement('details')
  details.className='reference'
  details.innerHTML='<summary>'+icon('book')+'<span>Detailed reference</span><small></small>'+icon('down')+'</summary><table><thead><tr><th>Syntax</th><th>What it does</th><th>Example</th></tr></thead><tbody></tbody></table>'
  details.querySelector('small').textContent=rows.length+' entries'
  const body=details.querySelector('tbody')
  let group
  for(const row of rows){
    if(rows.length>9&&row.section!==group){
      group=row.section
      const header=body.insertRow().insertCell()
      header.className='reference-section'
      header.colSpan=3
      header.textContent=group
    }
    const tr=body.insertRow()
    const term=tr.insertCell(), description=tr.insertCell(), link=tr.insertCell()
    const code=document.createElement('code')
    code.textContent=row.syntax
    term.append(code)
    display(description,row.description)
    const a=document.createElement('a')
    a.href=row.href
    a.textContent=row.label
    a.setAttribute('aria-label','Try '+row.syntax+' in '+row.label)
    a.insertAdjacentHTML('beforeend',icon('arrow'))
    link.append(a)
  }
  host.append(details)
  return details
}
