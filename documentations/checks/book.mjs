import {chromium} from 'playwright-core'
import assert from 'node:assert/strict'
import {readFile} from 'node:fs/promises'

const data=JSON.parse(await readFile(new URL('../dist/book.json',import.meta.url),'utf8'))
const base=process.env.BOOK_URL||'http://127.0.0.1:8147/'
const chrome=await chromium.launch({channel:'chrome',args:['--enable-unsafe-swiftshader','--disable-background-timer-throttling','--mute-audio']})
const errors=[]
try{
  const page=await chrome.newPage({viewport:{width:1400,height:950}})
  page.setDefaultTimeout(12000)
  page.on('console',v=>{if(v.type()==='error'){errors.push(v.text());console.log('Error',v.text().slice(0,240))}})
  page.on('pageerror',e=>{errors.push(e.message);console.log(e.message)})
  const open=async id=>{
    await page.goto(base+'#'+id)
    await page.getByRole('heading',{name:data[id].title,exact:true,level:1}).waitFor()
  }
  const first=page.locator('.spread').first()
  const field=(name,card=first)=>card.locator('[data-field="'+name+'"]').first()
  const snap=async name=>{
    if(process.env.CAPTURE)await page.screenshot({path:process.env.CAPTURE+'/book-'+name+'.png'})
  }
  // The standalone handbook has no homepage. Exercise both entry points in the site build.
  if(process.env.SITE_URL){
    const site=process.env.SITE_URL
    await page.goto(site+'/')
    await page.locator('.story .restart:enabled').waitFor({timeout:40000})
    await page.getByRole('link',{name:'Documentation',exact:true}).click()
    await page.waitForURL(base)
    await first.getByText('Live · Godot').waitFor({timeout:40000})
    const direct=await page.goto(site+'/docs')
    assert.equal(direct.status(),200)
    assert.equal(page.url(),base)
  }
  await open('start/welcome')
  await first.getByText('Live · Godot').waitFor({timeout:40000})
  await snap('welcome')
  await field('line').fill('Could you turn the page?')
  await first.getByText('Could you turn the page?').waitFor()
  await first.locator('.advance').click()
  await first.getByText(/I draw the pictures/).waitFor()
  await first.locator('.reset').click()
  await first.getByText(data['start/welcome'].examples[0].inputs.line).waitFor()
  await open('start/first')
  const cards=page.locator('.spread')
  for(const i of [1,0,1,0]){
    const live=cards.nth(i), inactive=cards.nth(1-i)
    await live.locator('.advance').click()
    await live.locator('canvas').waitFor()
    await inactive.locator('.actor').waitFor()
    assert.equal(await inactive.locator('.actor').getAttribute('data-face'),i?'happy':'calm')
    assert.equal(await inactive.locator('img').evaluateAll(images=>images.every(img=>img.naturalWidth>0)),true)
  }
  await snap('faces')
  await open('writing/values')
  // A change in dialogue may leave the art untouched. Watch the pictures
  // throughout the switch, including the frame before the new line arrives.
  await page.waitForFunction(()=>[0,1].every(i=>{
    const c=document.querySelectorAll('.scene canvas')[i]
    return c?.getContext('2d').getImageData(100,100,1,1).data[3]===255
  }))
  const stable=await page.evaluate(async()=>{
    const cards=[...document.querySelectorAll('.spread')].slice(0,2)
    const frame=card=>card.querySelector('.scene canvas').getContext('2d').getImageData(0,135,1024,96).data
    const images=cards.map(frame)
    if(images[0].every((v,k)=>v===images[1][k]))return 'both cards show the same picture'
    for(const index of [1,0,1,0]){
      cards[index].querySelector('.advance').click()
      for(let i=0;i<4;i++){
        await new Promise(requestAnimationFrame)
        for(const [j,card] of cards.entries()){
          if(!frame(card).every((v,k)=>v===images[j][k]))return 'changed picture '+j
        }
      }
    }
    return 'stable'
  })
  assert.equal(stable,'stable')
  await open('flow/labels')
  // A long script must scroll inside the editor without distorting the Godot frame.
  const checkFrame=async()=>assert.equal(await first.locator('.actor').evaluate(c=>{
    const {width,height}=c.getBoundingClientRect()
    return width>0 && Math.abs(height-width*c.height/c.width)<1
  }),true,'Keep the native scene aspect ratio')
  await checkFrame()
  assert.equal(await first.locator('.lines').evaluate(el=>{
    el.scrollTop=el.scrollHeight
    const reached=el.scrollTop>0 && el.lastElementChild.getBoundingClientRect().bottom<=el.getBoundingClientRect().bottom+1
    el.scrollTop=0
    return reached
  }),true,'Reach the end of the script')
  await field('target').selectOption('outside')
  await first.locator('.say').getByText('I’ll check the gate.',{exact:true}).waitFor()
  for(const width of [1400,390]){
    await page.setViewportSize({width,height:950})
    await first.locator('.stage').evaluate(el=>el.scrollIntoView({block:'center'}))
    await checkFrame()
    const offset=await page.evaluate(()=>scrollY)
    await first.locator('.expand').click()
    await checkFrame()
    await page.keyboard.press('Escape')
    assert.equal(await page.evaluate(()=>scrollY),offset,'Keep the page in place across preview expansion')
  }
  await page.setViewportSize({width:1400,height:950})
  await open('start/install')
  assert.equal(await page.locator('.guide button').count(),0)
  await page.locator('.guide .steps').first().getByText(/enable RenDot/).waitFor()
  await page.getByText('res://addons/rendot/plugin.cfg').waitFor()
  await snap('install')
  await open('start/project')
  assert.equal(await page.locator('.shot span').count(),2)
  await page.locator('.screenshot').getByText('Create Blank Game',{exact:true}).waitFor()
  await page.locator('.screenshot').getByText(/F5/).waitFor()
  await snap('editor')
  await open('start/parts')
  await page.getByRole('button',{name:'characters.tres'}).click()
  await field('name').fill('Lily')
  await first.locator('.name').getByText('Lily').waitFor()
  await page.getByRole('button',{name:'backgrounds/'}).click()
  await field('bg').selectOption('garden')
  await first.locator('.garden').waitFor()
  await snap('parts')
  await open('start/first-story')
  await first.getByText('Take it outside').click()
  await first.getByText('Can you hold the corners down?').waitFor()
  await first.locator('.replay').click()
  await first.getByText('Leave it by the window').click()
  await first.getByText('I’ll move the books first.').waitFor()
  await open('writing/markup')
  const tabs=page.locator('.variants button')
  for(let i=0;i<await tabs.count();i++){
    const tab=tabs.nth(i)
    await tab.click()
    const card=tab.locator('xpath=../..').locator('.spread')
    await card.getByText('Live · Godot').waitFor()
    assert.equal(await card.locator('.say').innerText().then(t=>t.includes('{')),false)
  }
  const contextTab=tabs.getByText('Translation context',{exact:true})
  await contextTab.evaluate(button=>button.scrollIntoView({block:'center'}))
  const y=await page.evaluate(()=>scrollY)
  for(const name of ['Weight','Reading','Translation context']){
    await tabs.getByText(name,{exact:true}).click()
    await page.evaluate(()=>new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(()=>resolve()))))
    assert.equal(await page.evaluate(()=>scrollY),y,'Keep the tab at the same position when changing examples')
  }
  const context=cards.last()
  await context.locator('.say').getByText('開く',{exact:true}).waitFor()
  await field('meaning',context).selectOption('shop_sign')
  await context.locator('.say').getByText('営業中',{exact:true}).waitFor()
  await field('locale',context).selectOption('ru')
  await context.locator('.say').getByText('Открыто',{exact:true}).waitFor()
  await field('meaning',context).selectOption('open_a_book')
  await context.locator('.say').getByText('Открыть',{exact:true}).waitFor()
  await context.locator('.reset').click()
  await context.locator('.say').getByText('開く',{exact:true}).waitFor()
  await tabs.getByText('Italic',{exact:true}).click()
  await first.locator('.say i').getByText('very').waitFor()
  await field('word').fill('really')
  await first.locator('.say i').getByText('really').waitFor()
  await page.locator('.variants button').getByText('Color',{exact:true}).click()
  await field('ink',page.locator('.spread').nth(1)).selectOption('#345baa')
  await page.locator('.spread').nth(1).locator('.reset').click()
  assert.equal(await field('word').inputValue(),'really')
  await page.evaluate(()=>window.scrollTo(0,0))
  await snap('tags')
  await open('writing/decorators')
  await tabs.getByText('Repel cursor',{exact:true}).click()
  const paint=first.locator('.with-effect canvas')
  await paint.evaluate(c=>c.scrollIntoView({block:'center'}))
  await page.mouse.move(0,0)
  await page.waitForFunction(()=>{
    const c=document.querySelector('.with-effect canvas')
    return c?.getContext('2d').getImageData(0,0,c.width,c.height).data.some((v,i)=>i%4===0&&v>0&&v<140)
  })
  const initial=await paint.evaluate(c=>c.toDataURL())
  const rect=await paint.boundingBox()
  await page.mouse.move(rect.x+.29*rect.width,rect.y+.55*rect.height)
  await page.waitForFunction(start=>document.querySelector('.with-effect canvas').toDataURL()!==start,initial)
  await first.locator('.replay').click()
  await page.waitForFunction(start=>document.querySelector('.with-effect canvas').toDataURL()===start,initial)
  await tabs.getByText('Paragraph',{exact:true}).click()
  await cards.last().getByText('Live · Godot').waitFor()
  assert.match(await cards.last().locator('.say').textContent(),/\S.*\n.*\S/)
  await open('writing/timing')
  await first.locator('.say').getByText(/Now lift the page/).waitFor()
  const timed=tabs.getByText('Timed paragraph',{exact:true}).locator('xpath=../..')
  await timed.locator('.box').evaluate(el=>el.scrollIntoView({block:'center'}))
  await timed.locator('.say').getByText(/Fold the paper\. …/).waitFor()
  await timed.locator('.say').getByText(/Now turn it over\./).waitFor()
  await tabs.getByText('Hand off',{exact:true}).click()
  await timed.locator('.name').getByText('Lou',{exact:true}).waitFor()
  await timed.locator('.say').getByText(/Three\. I counted\./).waitFor()
  await open('writing/progress')
  await first.locator('.advance').click()
  assert.equal(await page.locator('.log li').count(),1)
  await first.locator('.advance').click()
  assert.equal(await page.locator('.log li').count(),2)
  await field('record').selectOption('True')
  await first.locator('.advance').click()
  assert.equal(await page.locator('.log li').count(),2)
  await open('writing/voices')
  await first.locator('.advance').click()
  await first.getByText('It’s a portrait of my cat. He moved a lot.').waitFor()
  await page.locator('.together').getByText(/biscuit/).waitFor()
  await open('stage/images')
  await field('key').selectOption('dot calm hat')
  await first.locator('.say').getByText('I still need to draw it.').waitFor()
  await field('strict').selectOption('False')
  await first.locator('.say').getByText('I found a matching name.').waitFor()
  await open('stage/transitions')
  const turn=cards.nth(2)
  await turn.locator('.say').getByText('The train pulls away.').waitFor()
  await turn.locator('.advance').click()
  await turn.locator('.say').getByText('The mill comes into view.').waitFor()
  await open('screens/state')
  const press=card=>card.locator('.options button')
  await press(first).click()
  await first.locator('.options').getByText(/Open/).waitFor()
  await press(cards.nth(1)).click()
  await cards.nth(1).locator('.options').getByText(/Open/).waitFor()
  await first.locator('.reset').click()
  await first.locator('.options').getByText(/Closed/).waitFor()
  assert.match(await press(cards.nth(1)).innerText(),/Open/)
  await press(cards.nth(1)).click()
  await cards.nth(1).locator('.options').getByText(/Closed/).waitFor()
  await open('screens/layout')
  await field('layout').selectOption('VBoxContainer')
  await field('columns',cards.nth(1)).selectOption('2')
  await first.locator('.reset').click()
  assert.equal(await field('layout').inputValue(),'HBoxContainer')
  assert.equal(await field('columns',cards.nth(1)).inputValue(),'2')
  await snap('layout')
  await open('import/widgets')
  const structure=page.locator('.mapping')
  await structure.first().getByText(/TextureRect/).waitFor()
  await structure.first().getByText('add',{exact:true}).waitFor()
  await structure.nth(1).getByText('frame',{exact:true}).waitFor()
  await structure.nth(1).getByText(/PanelContainer/).waitFor()
  await structure.first().getByText(/Place a displayable/).waitFor()
  assert.equal(await page.locator('.guide :is(button,select)').count(),0)
  const findEntry=async term=>{
    await page.locator('#find').click()
    await page.locator('#query').fill(term)
    await page.locator('#query').press('Enter')
  }
  await findEntry('renpy.get_all_labels')
  const matched=page.locator('.aliases .search-hit')
  await matched.getByText('renpy.get_all_labels',{exact:true}).waitFor()
  await matched.getByText('story.labels',{exact:true}).click()
  await page.getByRole('heading',{name:data['flow/labels'].title,exact:true,level:1}).waitFor()
  await open('import/lookup')
  await page.getByText('$ renpy.show("pip", zorder=1)',{exact:true}).waitFor()
  await page.getByText('invoke stage.show("pip", zorder=1)',{exact:true}).waitFor()
  await findEntry('renpy.get_tts_voices')
  const declaration=page.locator('.declaration.search-hit')
  await declaration.getByText('renpy.get_tts_voices()', {exact:true}).waitFor()
  await declaration.locator('pre').getByText(/voices.is_empty/).waitFor()
  await declaration.locator('a[href^="#input/access"]').click()
  await page.locator('.guide').getByText(/returned IDs/).waitFor()
  await findEntry('renpy.show.zorder')
  await declaration.locator('mark').getByText('zorder=0',{exact:true}).waitFor()
  await declaration.locator('.parameters').getByText(/front sprite/).waitFor()
  await declaration.locator('a[href^="#data/services"]').click()
  await declaration.locator('mark').getByText('zorder',{exact:false}).waitFor()
  await open('release/director')
  const frame=first.locator('canvas.actor')
  const pixels=canvas=>canvas.getContext('2d').getImageData(0,280,canvas.width,1).data.join(',')
  const waitForFrame=previous=>page.waitForFunction(previous=>{
    const c=document.querySelector('.spread canvas.actor')
    const line=c.getContext('2d').getImageData(0,280,c.width,1).data
    return line[3]&&line.join(',')!==previous
  },previous)
  await waitForFrame('')
  const both=await frame.evaluate(pixels)
  await field('command').selectOption('hide dot')
  await first.locator('canvas[data-face=""]').waitFor()
  await waitForFrame(both)
  const pond=await frame.evaluate(pixels)
  await field('command').selectOption('scene bg garden')
  await first.locator('canvas[data-bg="bg garden"]').waitFor()
  await waitForFrame(pond)
  assert.equal(await field('place',cards.nth(1)).inputValue(),'center')
  await open('effects/color')
  await tabs.getByText('Grayscale',{exact:true}).click()
  const monochrome=gray=>page.waitForFunction(gray=>{
    const c=document.querySelector('.spread .scene canvas')
    const pixels=c.getContext('2d').getImageData(0,300,c.width,1).data
    if(!pixels[3])return false
    let colors=0
    for(let i=0;i<pixels.length;i+=4)if(Math.abs(pixels[i]-pixels[i+2])>8)colors++
    return gray?colors===0:colors>30
  },gray)
  await monochrome(true)
  await field('strength').selectOption('0')
  await monochrome(false)
  await first.locator('.reset').click()
  await monochrome(true)
  await open('stage/viewport')
  const at=(card,x,y)=>card.locator('.hint').filter({hasText:`x = ${x} · y = ${y}`}).waitFor()
  await at(first,0,0)
  await field('x').selectOption('984')
  await field('y').selectOption('1394')
  await at(first,984,1394)
  const map=cards.nth(2)
  await at(map,492,0)
  await map.locator('.advance').click()
  await at(map,492,574)
  await tabs.getByText('One bar',{exact:true}).click()
  await at(map,0,697)
  await map.locator('.advance').click()
  await at(map,98,697)
  await page.setViewportSize({width:390,height:844})
  await page.locator('#theme').click()
  await snap('phone')
  const issues=await page.evaluate(async routes=>{
    const issues=[]
    for(const id of routes){
      location.hash=id
      await new Promise(resolve=>setTimeout(resolve,70))
      if(document.querySelector('#nav [aria-current]')?.hash!=='#'+id)issues.push([id,'nav'])
      if(!document.querySelector('main .spread,main .screenshot,main .guide,main .directory'))issues.push([id,'missing lesson content'])
      if(document.querySelector('main select:not(.spread select),.guide button,.directory button,.exercise'))issues.push([id,'nonvisual controls'])
      if(document.documentElement.scrollWidth>innerWidth+1)issues.push([id,'overflow'])
      for(const tip of document.querySelectorAll('.live span')){
        if(tip.textContent!=='Live · Godot')issues.push([id,tip.textContent,tip.closest('.spread').querySelector('.hint').textContent])
      }
      for(const picker of document.querySelectorAll('select'))if(picker.options.length<2)issues.push([id,'redundant picker'])
    }
    return issues
  },Object.keys(data))
  console.log('Route issues',issues)
  assert.deepEqual(issues,[])
  assert.deepEqual(errors,[])
  console.log(Object.keys(data).length,'routes passed')
} finally{await chrome.close()}
