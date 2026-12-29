import {node,link,snippet,conversion} from './workshop.js'

// Parameter names are compared independently of defaults and types. A spelling
// match never implies that the full call will convert.
export const fieldName=field=>field.replace(/^(?:(?:in|out|inout) )?(?:[iub]?vec[234]|mat[234]|float|int|uint|bool|sampler2D) (\w+)$/,'$1').split(/\s*[:=]/,1)[0].replace(/^\*+/,'').trim()

const examples={
  'stage.show':{
    name:'Use a registered image name. Its first word normally supplies the replacement tag.',
    at_list:'Pass placements in order. A position such as left sets the starting point.',
    layer:'Choose the layer that will own the image. Use the same layer when hiding or querying it.',
    what:'Supply an explicit visual to display under the chosen name.',
    zorder:'Use a whole number. Give the front sprite a higher value than the one behind it.',
    tag:'Override the replacement tag to put a second copy of the same image on stage.',
    behind:'Use the tags of other images on the same layer to control drawing order.',
    atl:'Use a named ATL transform. Rebuild arbitrary Python animation in Godot.',
    transient:'Use a Boolean to mark a temporary display.',
    munge_name:'Leave this true. False requires manual adaptation of the source image names.'
  },
  'story.input':{
    prompt:'Pass a string as the first argument. The result target receives the submitted text.',
    default:'Prefill the editor with a string. It starts empty if omitted.',
    allow:'Supply a string of allowed characters or use an empty string or None to leave the list unrestricted. Exclusions still apply.',
    exclude:'Characters in this string cannot be entered. The default excludes both braces.',
    length:'Supply a positive integer to limit new characters. Zero and None lift the limit.',
    pixel_width:'A positive, finite pixel width caps each line in the field’s font. Zero and None lift the limit.',
    screen:'Use the registered input module name. Custom modules require single-line input.',
    mask:'Use one character to conceal a single line. None shows the entered text.',
    copypaste:'Set this to false to disable copy and paste in the editor.',
    multiline:'Use the built-in editor with no mask, custom module or show_ options.',
    with_none:'Use None or false. True needs a native transition checkpoint.',
    'show_*':'The prefix is removed before the argument reaches the module. Do not replace prompt.'
  },
  'renpy.music.register_channel':{
    name:'Use a nonempty channel name in an unconditional registration.',
    mixer:'The default mixer is sound. Use the channel-to-mixer map to change it.',
    loop:'A Boolean initializes the channel loop policy. Leave it unset to retain the default.'
  },
  'Character':{
    name:'A string labels the speaker. None hides the name. For a computed name, supply an expression with dynamic=True.',
    image:'Use the tag shared by the character’s stage images.',
    condition:'Use a condition expression to suppress the line when the expression is false.',
    voice_tag:'Use a stable string for per-speaker voice preferences.',
    kind:'Inherit another speaker’s options or choose nvl for dialogue that collects into a page.',
    ctc:'Choose the picture that appears when the line is waiting for a click.',
    ctc_pause:'Choose the prompt shown during an inline wait.',
    ctc_timedpause:'Choose the prompt shown for timed waits. The fallback is ctc_pause.',
    what_prefix:'Insert text before the spoken line.',
    what_suffix:'Append text to the spoken line.'
  },
  'Drag.snap':{
    x:'The horizontal destination is resolved against the parent width.',
    y:'The vertical destination is resolved against the parent height.',
    delay:'An active node uses a tween for positive durations. Zero moves immediately.',
    warper:'The native Callable receives progress from 0 to 1 and returns the interpolation weight. An empty Callable gives linear motion.'
  },
  'Drag':{
    d:'The source used one visual child, with the child style taking priority over d. Inspect that child in the generated scene. Transform the artwork separately from its hit area.',
    drag_name:'Use a unique string or integer. A converted group can restore a position by this key. Changing the original layout position invalidates the remembered coordinates.',
    draggable:'True by default. Turn it off for a stationary destination. A click or alternate action can still make it interactive.',
    droppable:'True by default. Turn it off on items that can move but should never receive a drop.',
    drag_raise:'When movement starts the group can move all joined members in front of their siblings. Check the resulting drawing order.',
    drag_handle:'The first two coordinates locate the handle inside the item. The last two give its size. Integer values are pixels and floats are fractions. A full-width title bar 30 pixels tall uses [0, 0, 1.0, 30]. Check Focus Mask if transparent parts should reject the initial press.',
    mouse_drop:'True chooses the first eligible destination under the pointer. False compares rectangular overlap, including transparent parts. With joined pieces the converted group uses the largest individual intersection per target.',
    drag_offscreen:'False confines the item. True permits movement beyond every edge. The strings horizontal and vertical free one axis. Two integers specify the minimum visible width and height. Four offsets move the left, right, top and bottom limits. A callable receives x and y and returns two finite coordinates. Keep a handle reachable after resizing.',
    activated:'Runs on initial press with the member list. Its return value is ignored. In a new scene begin feedback when a payload is offered.',
    dragging:'Receives the moving members on motion. For a pure preview keep movement local. Check a converted callback that returns a value because this may end the interaction.',
    dragged:'The first member receives the member list and a target or null on release. If this ends the active interaction, the target does not receive dropped.',
    dropped:'On an accepted drop, the receiver gets itself and the member list. Apply the result in _drop_data for a new Control. Avoid committing the same change in both callbacks.',
    drag_joined:'The handler receives the picked item and returns triples of item or name, x and y. Offsets describe a formation. Use unique members of the same group. Keep every piece reachable when the group moves.',
    drop_allowable:'Check the receiver and member list. Return a Boolean without changing state. On a new Control, put this check in _can_drop_data.',
    clicked:'A press released without movement sends the item to clicked. This can include a stationary destination. Use a Button for a command that only needs activation.',
    alternate:'Check right-click and stationary touch separately. The converted drag starts a half-second hold on touch and cancels it on movement. Provide a second visible command for keyboard users.',
    hovered:'Review the action that ran when the item gained focus. Connect pointer and keyboard entry explicitly on a new Control.',
    unhovered:'Review what must be cleared on leaving. Check both pointer and focus before removing a shared hint.',
    tooltip:'Check the generated tooltip. For a fixed native hint set tooltip_text and keep a visible equivalent for touch users.',
    snapped:'Receives the item, destination x and y, and completion flag. Grabbing an item during its tween can interrupt the move. Preserve the intended destination separately if it must survive interruption.',
    properties:'Check child placement, focus, drawing order and all visual states. The original could show different child styling at rest, on hover, while moving and over a valid destination.'
  },
  'DragGroup':{
    children:'Keep the pieces and receivers under a single parent. Imported groups require drag children. An item can have only one parent. Explicitly reparent it when moving between groups.',
    properties:'Inspect the bounds and placement. The parent defines the coordinate space for the group.',
    min_overlap:'The converted group accepts a nonnegative integer area in square pixels. A positive intersection is required even at zero. This threshold applies only to overlap selection. With equal maximum overlap the last eligible candidate wins.'
  },
  'story.menu':{
    items:'Supply choice rows. An interactive menu needs at least one selectable item.',
    interact:'False allows a menu with no selectable row. True waits for a selection.',
    screen:'Choose a registered menu module. The NVL page uses the nvl module.',
    type:'Use nvl with the nvl screen to present a page choice.',
    _layer:'Only None or "screens" is accepted. Place a custom layer on the native GUI scene.',
    args:'List of positional arguments for the registered module. None gives an empty list.',
    kwargs:'Dictionary of module arguments. Leave items to the menu. None gives an empty dictionary.',
    _args:'Alternate spelling of args. Supply one spelling only.',
    _kwargs:'Alternate spelling of kwargs. Supply one spelling only.'
  },
  'story.pause':{
    delay:'Seconds before automatic continuation. None waits for input.',
    predict:'Also wait for outstanding prediction work.',
    hard:'Block ordinary early dismissal for the timed wait.',
    modal:'Keep the pause modal while processing player input.'
  },
  'story.call_replay':{
    label:'Choose an existing label in the compiled story.',
    scope:'Set starting values in a dictionary with valid story names. Persistent data and reader preferences remain shared.'
  },
  'story.checkpoint':{
    data:'Store a serializable value to inspect during roll-forward.',
    hard:'Pass by name. A soft point can record data without adding a normal rollback stop.'
  },
  'random.randrange':{
    start:'With one argument this is the excluded stop. With two or three it is the first possible draw.',
    stop:'An excluded bound. The progression must contain at least one number.',
    step:'Use a nonzero integer, by default 1. Supply stop when passing a step.'
  },
  'ui.has_screen':{
    name:'Check a compiled module name. A closed screen can still be registered.'
  },
  'ui.get_screen':{
    name:'Use a string or a list. Search tags first, then names. The result is current screen information or None.',
    layer:'Omit this or use "screens". Other layers produce no match.',
    tag_only:'When true, skip the fallback search by registered name.'
  },
  'ui.get_screen_variable':{
    name:'Give the exact string key of an existing local. An unknown key is an error.',
    screen:'Supply the active screen name in the story. A call through NativeScreen.service can use its own name.',
    layer:'Use None or "screens". Another layer cannot resolve an open screen.'
  },
  'ui.set_screen_variable':{
    name:'Use a string key from the current screen’s local data.',
    value:'Pass a value suitable for story state. The call writes the local and returns no value.',
    screen:'Supply an open module in the story. A controller can let NativeScreen.service supply its own screen name.',
    layer:'Use None or "screens". A missing target is an error.'
  },
  'ui.queue_event':{
    name:'Use a nonempty event name or list of names for this player.',
    up:'True queues a release. False queues a press.',
    data:'Extra event fields use keyword arguments. Leave eventnames to the input system.'
  },
  'storage.can_load':{test:'The native slot check uses slotname. A second source argument does not change validation.'},
  'media.list_files':{common:'The native list uses the project’s own assets. This option does not add engine files.'},
  'filters.enable':{
    handle:'Give this instance an identifier. Reuse it to animate or disable the instance.',
    effect:'Use a catalog key such as grayscale. Two instances can use the same effect.',
    scope:'Choose stage (default), screen, characters or backgrounds.',
    strength:'Use 0 to 100. At 100 the full effect is visible.',
    parameters:'Supply a dictionary of effect-specific keys. Leave out a key to keep its catalog default.'
  },
  'renpy.fetch':{
    url:'Send the address in the payload to the registered platform_request scene.',
    method:'Default to POST with a body, GET without one. Redirects are disabled.',
    result:'Choose bytes, text or json. Check for None before reading the result.',
    timeout:'Set a timeout in seconds. The default is five.',
    data:'Use text or an array of bytes. Choose json instead for a JSON body.',
    json:'Supply a serializable JSON body. Leave data unset.',
    params:'Supply query parameters for the request.',
    headers:'Supply request headers in the payload.',
    content_type:'Specify the media type for the request body.'
  }
}

const playback={
  filenames:'One name or a nonempty list of filenames in playback order.',
  filename:'A filename or a nonempty playlist of filenames.',
  loop:'Use True to repeat, False for one pass or None for the channel policy.',
  fadein:'Time in seconds to bring in the new clip.',
  fadeout:'Time in seconds to fade out the outgoing clip.',
  relative_volume:'Finite, nonnegative gain applied to this clip before the category level.',
  clear_queue:'True discards pending items before adding this one. The current file keeps playing.',
  if_changed:'Keep the current position if this playlist contains the active clip.',
  synchro_start:'Accepted for import. The native player does not wait for another stream to start.',
  tight:'Leave unset or use False. True requires a custom playback arrangement.'
}
for(const service of ['music.play','music.queue','sound.play','sound.queue','music.stop','sound.stop'])
  examples[service]=playback
examples['music.set_audio_filter']={
  channel:'Name the stream to process. Use audio for the default one-shot effects channel.',
  audio_filter:'One effect, a list of at most 32 effects, or None to remove processing.',
  replace:'Also update the playing clip and any clips waiting in its queue.',
  duration:'Crossfade time in seconds for active replacement. Zero switches immediately.'
}

function overview(part,route,book){
  if(route==='import/lookup'){
    conversion(part,'$ renpy.show("pip", zorder=1)','invoke stage.show("pip", zorder=1)',
      'Give Pip a higher drawing order than Dot. In the imported script, check that the value 1 reached stage.show. Try −1 to put Pip behind Dot. If the report flags an expression, replace it in the editable project.')
    link(part,'#stage/show?example=5','Try both drawing orders →')
    return
  }
  const [example,lesson]={
    'data/services':['invoke story.input("Name", length=8) -> name\n"Hello, [name]!"','The input field accepts up to eight characters. Submitting Jo puts Jo in name, so the next line reads “Hello, Jo!”'],
    'gui/inspector':['Label → Control Binding\nText Expression    "Platform " + str(track)','Select the binding under the station sign. With track set to 3, the Label reads “Platform 3”. The Inspector calls this property Text Expression. Its script name is text_expression.'],
    'tools/fields':['rendot_script_inspect\n{"action": "read"}','Read the current text and its revision before preparing an edit.'],
    'godot/api':['var ticket = $Session.begin("gate")\nvar outcome = await ticket.wait()','With a configured RenDotStorySession child named Session, begin returns a ticket. Wait for it to read the result of the gate label.'],
    'effects/fields':['invoke filters.enable("ink", "pixelate",\n    parameters={"pixel_size": 32})','The pixel_size parameter belongs inside the parameters dictionary. Larger cells obscure more detail.']
  }[route]
  const target={'data/services':'flow/interaction','gui/inspector':'gui/bindings','tools/fields':'tools/script','godot/api':'godot/session','effects/fields':'effects/pixel'}[route]
  snippet(part,example)
  node(part,'p','',lesson)
  link(part,'#'+target,book[target].title+' →')
}

function topics(part,e,base){
  const sets=new Map()
  e.sections.forEach((section,s)=>{
    const folder=section.path?section.path.replace('res://addons/rendot/','').split('/').slice(0,-1).join('/'):''
    if(!sets.has(folder))sets.set(folder,[])
    sets.get(folder).push({section,s})
  })
  for(const [folder,items] of sets){
    if(folder)node(part,'h3','',folder)
    const nav=node(part,'nav','topics')
    nav.setAttribute('aria-label',folder||e.title)
    for(const {section,s} of items){
      const title=section.path?section.title.split(' · ')[0].split('/').pop():section.title
      link(nav,base+'&section='+s,title)
    }
  }
}

function parameters(entry,item,selected){
  const fields=item.fields
  const notes=examples[item.name]||examples[item.target]||{}
  const rows=[]
  for(const [i,field] of fields.entries()){
    const key=fieldName(field)
    const extra=item.extra?.includes(field)
    const nativeDefault=item.status&&Object.hasOwn(item.defaults||{},key)
    const target=item.destinations?.[key]
    const schema=item.role==='MCP request'||item.role==='Effect'
    const detail=[]
    if(schema)detail.push(field.slice(key.length).replace(/^\s*[:=]\s*/,''))
    if(extra)detail.push('Additional keyword')
    if(nativeDefault)detail.push('RenDot default '+item.defaults[key])
    if(field==='/')detail.push('Earlier arguments are positional only.')
    if(field==='*')detail.push('Pass the following arguments by name.')
    if(Object.hasOwn(notes,key))detail.push(notes[key])
    if(item.accepted&&!item.accepted.some(f=>fieldName(f)===key)&&key&&field!=='/'&&!field.startsWith('*'))detail.push('No same-name parameter in the destination signature.')
    if(detail.length||target)rows.push({i,label:schema?key:field,detail:detail.join(' · '),target})
  }
  if(!rows.length)return
  const list=node(entry,'dl','examples parameters')
  for(const {i,label,detail,target} of rows){
    const row=node(list,'div',i===selected?'located':'')
    node(node(row,'dt'),'code','',label)
    const dd=node(row,'dd','',detail)
    if(target)link(dd,target,target.startsWith('#godot/api')?'Godot signal →':'Inspector field →')
  }
}

function declaration(part,item,group,href,book,selected){
  const role=[item.context,item.status,item.role,item.arity?'Positional arguments '+item.arity:'',item.line?'Line '+item.line:''].filter(Boolean)
  const heading=node(part,'h3')
  link(heading,href,item.name)
  if(item.target&&item.target!==item.name)node(heading,'span','',' → '+item.target)
  node(part,'small','',role.join(' · '))
  const schema=item.role==='MCP request'||item.role==='Effect'
  const args=item.fields.map(f=>Object.hasOwn(item.defaults||{},f)?f+'='+item.defaults[f]:f)
  const signature=item.sig||(schema?item.name:item.name+'('+args.join(', ')+')')
  if(signature!==item.name){
    const line=node(node(part,'pre','signature'),'code')
    const field=item.fields[selected]
    const index=field?signature.indexOf(field,signature.indexOf('(')+1):-1
    if(index<0)line.textContent=signature
    else{
      line.append(signature.slice(0,index))
      node(line,'mark','',field)
      line.append(signature.slice(index+field.length))
    }
  }
  if(item.detail)node(part,'p','',item.detail)
  if(item.sample)snippet(part,item.sample)
  parameters(part,item,selected)
  const path=item.route||group.route
  const links=node(part,'div','destinations')
  if(path!==group.route)link(links,'#'+path,book[path.split('?')[0]].title+' →')
  if(item.inspector)link(links,item.inspector,'Inspector field →')
  if(item.api)link(links,item.api,'GDScript declaration →')
  if(item.options){
    const key=fieldName(item.fields[selected]||'')
    const i=item.accepted.findIndex(f=>fieldName(f)===key)
    link(links,item.options+(key&&i>=0?'&field='+i:''),item.options.startsWith('#data/services?example=3&')?'Imported arguments →':'RenDot arguments →')
  }
  if(!links.childElementCount)links.remove()
}

export function directory(part,e,book,route,index,params,group){
  part.classList.add('directory')
  const base='#'+route+'?example='+index
  if(!group){
    if(index===0)overview(part,route,book)
    if(e.instruction)node(part,'p','',e.instruction)
    topics(part,e,e.migration||base)
    return
  }
  link(part,base,'← '+e.title)
  node(part,'h2','',group.title)
  if(group.path)node(part,'code','file-path',group.path)
  if(group.guide)node(part,'p','',group.guide)
  if(group.route)link(part,'#'+group.route,book[group.route.split('?')[0]].title+' →')
  for(const [j,item] of group.items.entries()){
    const entry=node(part,'div','declaration')
    entry.dataset.entry=j
    const selected=params.get('entry')===String(j)&&params.has('field')?Number(params.get('field')):-1
    declaration(entry,item,group,base+'&section='+params.get('section')+'&entry='+j,book,selected)
  }
}
