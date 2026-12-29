"""Join versioned source names to the current compiler, resources and interactive lessons."""
from collections import defaultdict
import json
import re

from contracts import (ADDON, REFERENCE, clean, fields, mcp_fields, native_defaults,
                       registrations, scripts, shader_groups, table, visual_filters)

HELPERS = {
    'story.choice_checkpoint':'flow/menu', 'stage.showing_prefix':'stage/queries',
    'dialogue.register_id_prefix':'gui/dialogue', 'ui.preference':'screens/preferences',
    **dict.fromkeys(('ui.' + s for s in ('adjustment','adjustment_get','adjustment_set','adjustment_change')), 'screens/bars'),
    **dict.fromkeys(('ui.' + s for s in ('capture_style','capture_style_block','button_text_properties','button_properties','text_properties')), 'gui/theme'),
}
STATEMENTS = {
    'renpy.call':('call','flow/calls','Keep the default call options. Use return in the target label to resume the caller.'),
    'renpy.jump':('jump','flow/labels','Jump transfers control without pushing a return address. Check that the target label exists.'),
    'renpy.return_statement':('return','flow/calls','Return the value from the called label. Read it as _return in the caller.'),
    'renpy.say':('say','writing/say','Use literal dialogue with a character name, a quoted speaker or None. Only a Boolean interact override is handled here.'),
    'renpy.pause':('pause','writing/timing?example=3','A simple pause takes one duration. Assignments, zero delay and extra options use invoke story.pause.'),
    'renpy.with_statement':('with','stage/transitions','Apply the transition after a stage change. Assignment or always uses stage.with_transition.'),
    'renpy.show_screen':('show screen','screens/prompt?example=1','Use a module name or an expression and ordinary parameters. The story continues. Adapt custom underscore options.'),
    'renpy.hide_screen':('hide screen','screens/prompt?example=1','Supply only the module name or an expression. Adapt custom layer and tag handling in the controller.'),
    'renpy.call_screen':('call screen','screens/prompt?example=3','Call a registered module by name or expression. A single assignment receives its result. Pass ordinary parameters and adapt custom underscore options in the controller.'),
    'renpy.fetch':('story.interact','godot/platform?example=1','Register platform_request. Import uses the fetch operation for direct calls. Handle cancellation and request failure as None.'),
    'renpy.get_clipboard_text':('story.interact','godot/platform?example=0','Register platform_request. A direct text read becomes clipboard_text. Cancellation returns empty text.'),
    'renpy.retain_after_load':('pass','data/snapshot','A standalone call with no arguments becomes pass. Native slots already capture live variables, including edits during a screen wait.'),
    'nvl_clear':('nvl clear','writing/nvl','Clear the current page before adding the next set of lines.'),
    'nvl_show':('nvl show','writing/nvl','Display the page through the registered NVL module.'),
    'nvl_hide':('nvl hide','writing/nvl','Hide the page without discarding its lines.'),
    'nvl_menu':('story.menu','writing/nvl','One items argument becomes an NVL menu with screen and type both set to nvl.'),
}
INITIALIZERS = {
    'gui.init':('Design size','editor/settings','Literal width and height set the design size. Use a literal field of view between 0 and 180 degrees. Set the game window options in Godot.'),
    'renpy.music.register_channel':('Audio channels','audio/routing','A static call registers name, mixer and loop in GameConfig. The mixer defaults to sound. Other options need a native channel scene.'),
    'renpy.add_layer':('Stage layers','stage/layers','Use an unconditional literal name and exactly one of above or below. Existing layers are skipped. Review sticky and menu_clear on the result.'),
    'Character':('Character catalog','writing/say?example=0','Check the alias and Display Name in game/characters.tres. Match the Image Tag to the stage image. Put shared layout in the say module and speaker-specific overrides on the character.'),
    'DynamicCharacter':('Character catalog','writing/say?example=2','Inspect the imported name expression. Set Display Name to the expression and enable dynamic in Dialogue Style Overrides. Initialize its variables in state.tres.'),
    'NVLCharacter':('Dialogue Mode','writing/nvl','Select NVL in the character catalog. The page collects successive lines until nvl clear. Edit its layout in the NVL module.'),
    'renpy.register_statement':('Story Method','godot/methods','Import recognizes restricted literal registrations with preceding callbacks in python early. For custom behavior, register a typed method on the player and call it by its declared name.'),
    'define.move_transitions':('Named transitions','stage/transitions','A supported unconditional initialization call produces a family of named transitions. Check enter, leave and move timing on separate changes.'),
    'achievement.register':('Achievement catalog','extras/achievements','Unconditional initialization with a literal ID creates a catalog entry. Check its Title, Target and optional Steam names. Enable synchronization separately.'),
    'achievement.has':('achievement.is_unlocked','extras/achievements?example=5','For a registered ID, query the unlocked flag. Profile progress survives rollback.'),
    'achievement.get_progress':('achievement.progress','extras/achievements?example=4','Read the stored count for the registered ID.'),
    'achievement.progress':('achievement.set_progress','extras/achievements?example=1','For a registered ID, pass the new count as the second argument. The source call writes progress. Native achievement.progress reads it.'),
}
DESTINATIONS = {
    'import/scope':'start/parts','import/run':'editor/assets','import/report':'release/checks',
    'import/syntax':'data/syntax','import/tables':'data/collections','import/math':'data/expressions',
    'import/statements':'godot/methods','import/screens':'gui/modules','import/widgets':'screens/layout',
    'import/styles':'gui/theme','import/actions':'screens/actions','import/ranges':'screens/bars',
    'import/files':'screens/files','import/media':'audio/channels','import/gallery':'extras/cg',
    'import/platform':'input/devices','import/keys':'input/actions','import/properties':'gui/theme',
    'import/verify':'release/checks',
}
UI_ROUTES = [
    ('flow/calls',r'^(Jump|Call)$'), ('flow/contexts',r'^CallInNewContext$'),
    ('flow/lifecycle',r'^(Quit|Start)$'), ('writing/read',r'^Skip$'),
    ('godot/methods',r'^(OpenURL|CopyToClipboard)$'),
    ('screens/files',r'File|QuickSave|QuickLoad|Continue|CurrentScreenName'),
    ('screens/prompt',r'^(Show|Hide|ShowTransient|ToggleScreen)$'),
    ('gui/routes',r'MainMenu|ShowMenu|Confirm|Quit|^Start$'),
    ('screens/preferences',r'Preference'), ('screens/focus',r'Focus|Tooltip|nearrect|mousearea'),
    ('input/devices',r'Gamepad'), ('extras/cloud',r'UploadSync|DownloadSync'),
    ('audio/voice',r'Voice|CharacterVolume'), ('audio/mixer',r'Mixer|Mute|PauseAudio|AudioPositionValue'),
    ('audio/channels',r'^(Play|Stop|Queue)$'), ('input/actions',r'QueueEvent|^key$|keysym'),
    ('flow/replay',r'Replay'), ('data/rollback',r'RollForward|Rollback'),
    ('screens/drag',r'(?i)drag'), ('stage/viewport',r'(?i)viewport|vpgrid|scroll'),
    ('screens/input',r'(?i)input'), ('screens/bars',r'(?i)bar|value$|adjustment'),
    ('screens/state',r'Variable|Dict|Field|SetMembership|AddToSet|RemoveFromSet'),
    ('screens/buttons',r'(?i)button|hotspot|imagemap|areapicker'), ('gui/dialogue',r'^text$|^label$'),
    ('gui/bindings',r'timer|dismiss|^on$|^Function$'), ('stage/portraits',r'SideImage'),
    ('screens/layout',r'(?i)^(fixed|vbox|hbox|grid|frame|window|side|null|transform|add)$'),
    ('gui/transition',r'^With$'), ('godot/methods',r'ExecJS|OpenDirectory'),
]
CONFIG_ROUTES = [
    ('audio/voice','voice'), ('audio/mixer','audio|sound|mixer|music|mute'),
    ('input/access','tts|accessib|self_voic'), ('data/rollback','rollback'), ('language/select','language|translate'),
    ('input/cursor','mouse|cursor'), ('input/actions','keymap|key_|pad_'), ('data/autosave','autosave|quicksave'),
    ('data/slots','save|load'), ('stage/layers','layer'), ('writing/progress','history'),
    ('gui/dialogue','say_|dialogue|namebox|nvl'), ('gui/transition','transition'),
    ('gui/theme','font|color|style|text_size'), ('editor/playback','skip|afm|text_cps'),
    ('godot/methods','callback|_function'), ('gui/routes','screen|menu'),
]
EXTENSIONS = {'achievement':'extras/achievements','gallery':'extras/cg','rendot':'extras/endings',
              'is_ending_unlocked':'extras/endings','unlock_ending':'extras/endings'}


def match_route(name, rules, fallback):
    return next((route for route,pattern in rules if re.search(pattern,name)),fallback)


def destination(topic, name, fallback, context=''):
    if name in HELPERS:
        return HELPERS[name]
    if name=='Platform flags':
        return 'input/cursor?example=0'
    if name in INITIALIZERS:
        return INITIALIZERS[name][1]
    if name in ('InputValue','BarValue') or name.startswith(('BarValue.','InputValue.')):
        return 'screens/input' if name.startswith('InputValue') else 'screens/bars'
    if name in ('MultiPersistent','MultiPersistent.save'):
        return 'data/shared'
    if name=='renpy.register_persistent':
        return 'data/persistent?example=3'
    if name in ('MouseDisplayable','MouseDisplayable.add','MouseMove','renpy.set_mouse_pos','renpy.get_mouse_name','renpy.get_mouse_names','renpy.is_mouse_visible'):
        return 'input/cursor'
    if name.startswith(('preferences.get_m','preferences.set_m')):
        return 'audio/mixer'
    if name.startswith('MusicRoom.'):
        return 'audio/room'
    if name.startswith('Gallery.'):
        return 'extras/cg'
    if name.startswith('renpy.StatementInfo'):
        return 'writing/progress'
    if name.startswith('config.') and name.endswith('_layers'):
        return 'stage/layers'
    if topic in ('screen_actions','screen_python','screens','import/widgets','import/actions','import/ranges','import/styles','import/media','import/platform'):
        if name in ('Language','ChangeResourcePathTranslation','_','__','_p'):
            return 'language/select'
        if name in ('renpy.image','renpy.copy_images','im.Crop','Tile','Crop','Animation','Window','At','Move'):
            return 'stage/images' if name.startswith('renpy.') else 'stage/compose'
        if name=='Text images':
            return 'stage/display?example=2'
        if name.startswith(('FontGroup','ParameterizedText')):
            return 'writing/text-tools'
        return match_route(context.lower() if topic=='screens' and context else name, UI_ROUTES, fallback)
    if topic in ('config','gui','preferences','store_variables'):
        return match_route(name,CONFIG_ROUTES,fallback)
    if topic=='import/syntax':
        return {'translate':'language/resources','init python':'data/init','Older text effects':'writing/decorators','Reading defaults':'editor/playback'}.get(name,fallback)
    if topic=='import/properties':
        return {'Viewport':'stage/viewport','Bar':'screens/bars','Interaction':'gui/bindings','Containers':'screens/layout','Position':'screens/layout','Bounds':'screens/layout'}.get(name,fallback)
    if topic=='import/screens' and name=='style':
        return 'gui/theme'
    if topic=='rooms' and 'MusicRoom' in name:
        return 'audio/room'
    if topic=='rooms' and 'replay' in name.lower():
        return 'flow/replay'
    if topic=='achievement' and 'steam' in name.lower():
        return 'extras/steam'
    if topic=='save_load_rollback' and ('rollback' in name or 'checkpoint' in name):
        return 'data/rollback'
    if name in ('Attribute','Condition','ConditionGroup','LayeredImage','LayeredImage.add'):
        return 'stage/layered'
    return fallback


def owners(pages, import_only=False):
    best = {}
    for route, page in pages.items():
        if route.startswith('import/') != import_only or route=='import/calls':
            continue
        for i, demo in enumerate(page['examples']):
            uri = route+'?example='+str(i)
            def remember(name, rank, detail):
                if name and rank > best.get(name, (0,))[0]:
                    best[name] = (rank,uri,clean(detail))
            for row in demo.get('terms',[]):
                text=row[0]
                for name in re.findall(r'\b[\w.]+(?=\s*\(|$)',text):
                    remember(name, 5 if text.startswith(name) else 3, row[1])
                remember(text, 5, row[1])
            first = (demo.get('terms') or [['',demo.get('hint','')]])[0][1]
            room=re.match(r'service\("(room\.\w+)"', demo.get('code',''))
            if room:
                remember(room[1],5,first)
            else:
                remember(demo.get('title'),4,first)
            for name in re.findall(r'\b[\w.]+(?=\s*\(|$)',demo.get('code',''),re.M):
                remember(name,1,first)
    return {name: data[1:] for name,data in best.items()}


def card(title, groups, instruction=''):
    return dict(kind='directory', title=title, code='', inputs={}, sections=groups, instruction=instruction)


def link(pages, uri):
    return ['#'+uri,pages[uri.split('?')[0]]['title']]


def address(route, example, section, entry):
    return f'{route}?example={example}&section={section}&entry={entry}'


def by_name(cards, route):
    return {item['name']:address(route,i,j,k) for i,c in enumerate(cards)
            for j,g in enumerate(c['sections']) for k,item in enumerate(g['items'])}


# New story expressions create visuals, transitions and playlist state.
# A name in a converted lesson or in the compiler alone does not make a
# screen action part of the authoring interface.
VISUALS = set("""AlphaBlend AlphaDissolve AlphaMask ComposeTransition Composite
    ConditionSwitch CropMove Dissolve Fade Flatten Image ImageDissolve LiveComposite
    MoveTransition Movie MultipleTransition MusicRoom Pause Pixellate Position
    PushMove ShowingSwitch Solid Swing Text Transform""".split())
ACTION_READERS = {
    'ui.dispatch':('screens/actions','Connect a Button’s pressed signal to a controller method. Dispatch appears in generated scripts that queue an action descriptor.'),
    'ui.is_sensitive':('gui/bindings','The generated query checks whether an action can run. Set disabled on a Button or bind Enabled Expression to a condition.'),
    'ui.is_selected':('gui/bindings','The generated query tests an action’s selected state. For a toggle button, enable toggle_mode and use button_pressed.'),
    'GetFocusRect':('screens/focus','Use get_global_rect() on the focused Control. After a layout change, wait for the Container to sort its children before reading the rectangle.'),
}
def conversion(name):
    return (name in HELPERS or name in ACTION_READERS or
            name[0].isupper() and name not in VISUALS and
            name not in ('OS.has_environment','MusicRoom.add','MusicRoom.is_unlocked'))

def native_cards(pages, native, imported, services, specs):
    groups = [defaultdict(list) for _ in range(4)]
    notes = migration_notes()
    limits = table('language/call_contracts','ARITY')
    values={}
    for line in (REFERENCE/'values.txt').read_text().splitlines():
        if not line or line.startswith('#'):
            continue
        sig,sample,detail=line.split('|')
        values[sig.split('(')[0].split('.')[-1]]=dict(sig=sig.strip(),sample=sample,detail=detail)
    for name,keys in sorted(specs.items()):
        prefix=name.split('.')[0]
        if name in HELPERS:
            bucket,topic,role=3,'Conversion helpers','Generated helper'
        elif name in ACTION_READERS:
            bucket,topic,role=3,'Actions and focus','Action bridge'
        elif name in services:
            bucket,topic,role=0,prefix,'Native service'
        elif prefix in EXTENSIONS:
            bucket,topic,role=1,EXTENSIONS[prefix].split('/')[1].title(),'Optional extension'
        elif name.startswith('Gallery.'):
            bucket,topic,role=3,'Gallery members','Imported gallery'
        elif conversion(name):
            bucket,topic,role=3,'Control actions and values','Imported expression'
            if name.startswith('MusicRoom.'):
                topic='Music room actions'
            elif name in INITIALIZERS:
                topic='Character declarations'
            elif name.startswith(('File','Quick')):
                topic='File actions'
        elif name.startswith('MusicRoom'):
            bucket,topic,role=2,'Music room','Playlist'
        else:
            bucket,topic,role=2,'Values' if name[0].islower() else 'Visuals and transitions','Expression'
        uri, detail=native.get(name, ('',''))
        if bucket==3:
            old = imported.get(name)
            src = old[0].split('?')[0] if old else 'import/actions'
            uri=destination(src,name,DESTINATIONS.get(src,'screens/actions'))
            if old:
                detail=old[1]
        if prefix in EXTENSIONS and not uri:
            uri=EXTENSIONS[prefix]
        if name.startswith('Gallery.'):
            uri='extras/cg'
            detail=imported[name.replace('Gallery.','album.')][1]
        if name.startswith('MusicRoom.'):
            member=name.replace('MusicRoom.','room.')
            if member in imported:
                uri,detail='audio/room?example=3',imported[member][1]
            else:
                uri,detail=native[member]
        if name in ACTION_READERS:
            uri,detail=ACTION_READERS[name]
        if name in INITIALIZERS and bucket==3:
            _,uri,detail=INITIALIZERS[name]
        if name=='Pause':
            uri='stage/transitions'
        if not uri:
            if bucket==0:
                raise ValueError('Missing lesson for '+name)
            uri=match_route(name,UI_ROUTES,'screens/actions')
        if name in ('is_ending_unlocked','unlock_ending','rendot.endings.lock'):
            detail='The ending extension resolves this operation from an ending ID. Write the ending.<id> form shown in the example.'
        if not detail:
            detail=clean(pages[uri.split('?')[0]]['goal'])
        item=dict(name=name, role=role, fields=keys, route=uri, detail=detail)
        if bucket==3:
            item.update(notes.get(('screen_actions',name),notes.get(('screen_python',name),{})))
        if topic=='Values':
            item.update(values[name])
        if name in limits:
            left,right=limits[name]
            item['arity']=str(left) if left==right else f'{left}–{right}'
        groups[bucket][topic].append(item)
    titles = ['Registered services','Optional extensions','Expressions and values','Migration · generated calls']
    tips = ['Argument names describe the role of each value. The linked examples show how to call the service and where it waits for a reply.',
            'Enable the matching extension before using its operations.',
            'Use value expressions in assignments and conditions. Visual expressions supply images and transitions. Square brackets around an argument in a signature indicate that it is optional.',
            'These links open the migration guide. It explains the names found in imported resources and the Godot Controls that take over their work.']
    return [card(title,[dict(title=key,items=items) for key,items in sorted(group.items(),key=lambda p:p[0]!='story')],tip)
            for group,title,tip in zip(groups,titles,tips)]


def link_imports(pages, native, imported, aliases, source_links, service_links):
    seen={}
    for route,page in pages.items():
        if not route.startswith('import/'):
            continue
        for demo in page['examples']:
            if 'mappings' not in demo:
                title=demo['title']
                dest=destination(route,title,DESTINATIONS[route])
                if title in native and not conversion(title) and route not in ('import/widgets','import/properties','import/keys','import/styles') and title not in ('Jump','Call','Start','Quit'):
                    dest=native[title][0]
                demo['nativeLink']=link(pages,dest)
                source_name=title.replace('album.','Gallery.')
                if route=='import/widgets':
                    source_name='widget.'+title
                if source_name in source_links:
                    demo['optionsLink']='#'+source_links[source_name]
                continue
            demo['rows'],demo['terms']=[],[]
            for alias,target in demo.pop('mappings').items():
                seen[alias]=target
                uri=HELPERS[target] if target in HELPERS else (ACTION_READERS.get(target) or native[target])[0]
                caption='Generated helper' if target in HELPERS else 'Converted call'
                note=imported[target][1] if target in HELPERS else (ACTION_READERS.get(target) or native[target])[1]
                demo['terms'].append([alias,f'{caption} · `{target}`','',{'index':len(demo['rows'])}])
                demo['rows'].append([alias,target,note,*link(pages,uri),'#'+source_links.get(alias,service_links[target])])
    if seen!=aliases:
        raise ValueError('Update the import call groups to match NativeAPI.SOURCE_NAMES')


def apply_settings(legacy, properties, native):
    fields=table('editor/project_setting_import','FIELDS')
    inspector={}
    for s,group in enumerate(properties):
        if group['path'].endswith(('/runtime/playback_settings.gd','/runtime/game_config.gd')):
            for i,item in enumerate(group['items']):
                inspector[item['name']]='#'+address('gui/inspector',0,s,i)
    names={r['name'] for g in legacy[1]['sections'] for r in g['items']}
    extra=[dict(name=name,role='source setting',sig=name,fields=[]) for name in fields if name not in names]
    if extra:
        legacy[1]['sections'].append(dict(title='Additional import settings',items=extra))
    constraints={
        'text_speed':'Use 0 to 200 characters per second.',
        'auto_time':'Use 0 to 30 seconds.',
        'afm_characters':'Use a positive count.',
        'auto_choice_delay':'Use a nonnegative delay in seconds.',
        'afm_bonus':'Use a nonnegative bonus.',
        'skip_delay':'Use a nonnegative delay in milliseconds.',
        'dialogue_window':'Choose auto, show or hide.',
        **dict.fromkeys(('music_volume','sound_volume','voice_volume'),'Use a volume from 0 to 1.'),
        **dict.fromkeys(('autosave_slots','quicksave_slots'),'Use a whole number from 0 to 1000.'),
        **dict.fromkeys(('history_entries','nvl_page_lines'),'Use a nonnegative integer. None is stored as −1.'),
    }
    project={
        'config.name':('title','editor/settings','Use a nonempty string. The imported title appears in the game registration.'),
        'config.version':('version','editor/settings','Use a nonempty string. Check the release version in the game registration.'),
        'config.layers':('stage_layers','stage/layers','Import reads a literal layer list. Check drawing order in the game registration. Interface layers belong to the GUI.'),
        'config.window_icon':('Project icon','editor/settings','Import resolves the asset path. Choose a PNG or SVG in Godot if the converter reports another format.'),
        'config.thumbnail_width':('Thumbnail width','data/metadata','Use a literal integer from 1 to 8192 for the saved image width.'),
        'config.thumbnail_height':('Thumbnail height','data/metadata','Use a literal integer from 1 to 8192 for the saved image height.'),
    }
    for section in legacy[1]['sections']:
        for item in section['items']:
            name=item['name']
            if name in fields:
                dest=fields[name]
                declaration='default' if name.startswith('preferences.') else 'define'
                info=constraints.get(dest,'Choose a Boolean value.')
                detail=f'Import can move a supported literal {declaration} into Playback Settings. Edit {dest} in the Inspector. {info} Check a fresh profile before testing reader overrides.'
                route=native.get(name.split('.')[-1],('editor/playback',))[0]
                route={'dialogue_window':'writing/window','nvl_page_lines':'writing/nvl','history_entries':'writing/progress',
                       'autosave_slots':'data/autosave','quicksave_slots':'data/autosave','auto_time':'writing/read?example=6',
                       'auto_forward_after_click':'writing/read?example=9','sustain_voice':'audio/voice','wait_for_voice':'audio/voice'}.get(dest,route)
                item.update(status='Playback setting',target=dest,detail=detail,route=route,inspector=inspector[dest])
            elif name in project:
                dest,route,detail=project[name]
                item.update(status='Project setting',target=dest,route=route,detail=detail)
                if dest in inspector:
                    item['inspector']=inspector[dest]
    for group in legacy[0]['sections']:
        for item in group['items']:
            dest={'gui.init':'design_size','renpy.music.register_channel':'audio_channel_mixers','renpy.add_layer':'stage_layers'}.get(item['name'])
            if dest:
                item['inspector']=inspector[dest]


def apply_controls(legacy, properties, methods):
    # A screen-language option belongs to its owning widget. In particular a
    # Timer's action, a Button's action and a Bar's action fire at different times.
    inspector={}
    api={}
    for route,groups,index in [('gui/inspector',properties,inspector),('godot/api',methods,api)]:
        for s,group in enumerate(groups):
            if '/presentation/native_ui/' not in group['path']:
                continue
            script=group['path'].split('/')[-1][:-3]
            for i,item in enumerate(group['items']):
                index[script+'.'+item['name']]='#'+address(route,0,s,i)
    buttons={
        'action':('action_expression','screens/actions','Connect pressed to the module controller. For a choice button, keep the action supplied by its own item.'),
        'sensitive':('enabled_expression','gui/bindings?example=2','Set Enabled Expression to a Boolean condition. A disabled button keeps its place in the layout.'),
        'selected':('selected_expression','gui/bindings?example=3','Set Selected Expression to the value that should mark this option. Test its appearance before and after a press.'),
    }
    button_events={
        'alternate':(6, 'The source offered a second action on a right click or a long touch. A converted binding checks the enabled control under the pointer and handles a right-button release. Provide an explicit touch target and test that only the secondary command runs.'),
        'keysym':(3, 'The converted direct shortcut can trigger the main action without hovering the control. Check that its action exists and that the button is visible and enabled. In a new scene assign a Shortcut with the required input events.'),
        'alternate_keysym':(6, 'This shortcut belonged to the secondary action. Import can bind the key when that action exists. Set a Shortcut on a separate Details button if the command must also be reachable without a mouse.'),
        'hovered':(5, 'The source ran an action on gaining focus. A converted button combines pointer and keyboard focus into a single entry and skips preview mode. Test in Play. Connect mouse_entered and focus_entered to the same update in a new controller.'),
        'unhovered':(5, 'This ran on loss of focus. In a converted button leaving with the pointer does not end keyboard focus. Check the last exit in Play. Connect mouse_exited and focus_exited, then check both states before hiding a hint.')
    }
    events={
        'Timer':'Connect Timer.timeout. Choose one_shot for a single callback and stop the timer when the module closes.',
        'Key':'Map the shortcut in Input Map and handle the action while this module owns input.',
        'Dismiss':'Handle the dismiss input in the controller. Consume it before advancing the underlying story.',
    }
    settings={
        ('Screen Statement','modal'):('screen.is_modal','gui/modules','Check whether this module blocks interaction with the scene underneath.'),
        ('Screen Statement','tag'):('screen.screen_tag','gui/routes','Use the same tag for mutually exclusive modules. Check that showing one removes the previous instance.'),
        ('Nearrect','preferred_side'):('near_rect.preferred_side','screens/focus?example=5','Choose top, bottom, left or right. Bottom is the default. Check the opposite side when there is insufficient room, and the alignment along the other axis at both edges.'),
        ('Nearrect','invert_offsets'):('near_rect.invert_offsets','screens/focus?example=5','False keeps child offsets. True reverses both offsets when the popup switches sides. Test near each edge of the parent.'),
        ('Grid','transpose'):('container.transpose','screens/layout?example=1','The imported grid can fill columns first. Check Transpose on the converted container. A new GridContainer fills rows first, so arrange the children in the scene tree in the desired row order.'),
        ('Bar','value'):('control_binding.value_expression','screens/bars?example=2','A numeric value and range convert to a static reading. A value object supplies its own limits. Check ValueBinding on the converted Range. For a new reading set Value Kind to number and enter the count in Value Expression. For an editable slider connect value_changed.'),
    }
    for group in legacy[2]['sections']:
        for item in group['items']:
            if item['role']!='screen property':
                continue
            widget=item.get('context')
            name=item['name']
            binding=settings.get((widget,name))
            if widget in ('Button','Hotspot','Imagebutton','Textbutton'):
                if name in buttons:
                    field,route,detail=buttons[name]
                    binding=('control_binding.'+field,route,detail)
                elif name in button_events:
                    example,detail=button_events[name]
                    item.update(route='screens/buttons?example='+str(example),detail=detail)
            if binding:
                field,route,detail=binding
                item.update(inspector=inspector[field],route=route,target=field,status='Control binding',
                            detail=detail if widget=='Bar' else item['detail']+' '+detail)
            elif name=='action' and widget in events:
                item['detail']+=' '+events[widget]
    for group in legacy[0]['sections']:
        for item in group['items']:
            name=item['name']
            field={'Action.get_selected':'selected','Action.get_sensitive':'sensitive','Action.__call__':'action'}.get(name)
            if field:
                dest,route,detail=buttons[field]
                item.update(target=dest,route=route,inspector=inspector['control_binding.'+dest],status='Controller adaptation',
                            detail='Recreate custom Python behavior in the controller. '+detail)
            if name=='renpy.set_focus':
                item.update(status='Controller adaptation',target='Control.grab_focus()',route='screens/focus',detail='Resolve the intended Control after the module is visible. Enable keyboard focus on it and call grab_focus().')
            if name in ('renpy.get_displayable','renpy.get_displayable_properties'):
                item.update(status='Controller adaptation',target='Node.get_node()',route='gui/bindings',detail='Locate the converted child in the scene tree. Bind a NodePath in the controller, resolve the Control and read its actual properties.')
            if name in ('Drag.snap','Drag.top','Drag.bottom','DragGroup.get_child_by_name'):
                method=name.split('.')[1]
                prefix='drag_group' if name.startswith('DragGroup.') else 'drag'
                detail={'snap':'Call snap on the converted node. Move custom Python easing into GDScript. Listen for snapped and inspect its completed flag.',
                        'top':'Call top on the converted node to move it in front of its siblings.',
                        'bottom':'Call bottom on the converted node to move it behind its siblings.',
                        'get_child_by_name':'Call get_child_by_name on the converted group with the drag identifier. Check the returned child before using it.'}[method]
                item.update(status='Godot method',target=prefix+'.'+method,detail=detail,api=api[prefix+'.'+method])
            if name in ('DragGroup.add','DragGroup.remove'):
                target='add_child' if name.endswith('add') else 'remove_child'
                item.update(status='Scene tree',target='Node.'+target,detail='Use '+target+' on the group in its Godot controller. Check node ownership and the order of children before reusing a drag item.')
            if name=='Drag':
                item['accepted']=sum((table('presentation/native_ui/drag',key) for key in ('FIELDS','EVENTS','PREDICATES')),[])
                item.update(status='Control and signals',target='Drag Control',route='screens/drag?example=1',detail='The converted Control tracks position and size in parent coordinates. Check the generated callback methods. A supported return value can answer the current interaction. In a new scene use a drag preview, validate the payload on the receiving Control and commit only there.')
                item['destinations']={}
                for field in table('presentation/native_ui/drag','FIELDS')+table('presentation/native_ui/drag','EVENTS'):
                    key='drag.'+field
                    if key in inspector or key in api:
                        item['destinations'][field]=inspector.get(key) or api[key]
            if name=='DragGroup':
                item.update(target='Drag group',status='Control binding',accepted=['min_overlap'],inspector=inspector['drag_group.min_overlap'],route='screens/drag?example=2',detail='The source shared a fixed area between the members. The converted group compares the rectangles of eligible children unless Mouse Drop is enabled. In a new scene choose receiver Controls or compute a grid cell from the drop point.')
            if name in ('FileTime','FileScreenshot','FileSaveName','FileSlotName'):
                dest={'FileTime':'date_format','FileScreenshot':'screenshot_path','FileSaveName':'name_path','FileSlotName':'number_path'}[name]
                item['inspector']=inspector['file_slot_binding.'+dest]
                item['detail']+=' Inspect '+dest+' on the slot binding of the converted save row.'


def migration_notes():
    # A name such as "action" has a different meaning on each source widget.
    notes = {}
    for line in (REFERENCE/'guidance.txt').read_text().splitlines():
        if not line or line.startswith('#'):
            continue
        if line.startswith('@'):
            topic = line[1:]
            continue
        key, route, detail, *sample = line.split('|')
        note = dict(route=route, detail=detail)
        if sample:
            note['sample'] = sample[0].replace('\\n','\n')
        notes[topic,key] = note
    return notes


def source_cards(pages, native, imported, aliases, specs, service_links):
    platforms=table('language/native_api','SOURCE_PLATFORMS')
    visuals={
        'im.AlphaMask':'AlphaMask','im.Blur':'blur','im.FactorScale':'zoom','im.Flip':'xzoom','im.Tile':'xtile',
        'im.Grayscale':'grayscale','im.Sepia':'sepia','im.Crop':'crop','im.MatrixColor':'curves',
        'brightness':'brightness_contrast','contrast':'brightness_contrast','hue':'hue_saturation','saturation':'hue_saturation',
        'desaturate':'grayscale','invert':'invert','sepia':'sepia','colorize':'gradient_map','tint':'gradient_map',
        'spline':'curves'
    }
    topics = {}
    for row in (REFERENCE/'topics.txt').read_text().splitlines():
        key, title, route, guide = row.split('|')
        topics[key] = (title,route,guide)
    contexts = json.loads((REFERENCE/'contexts.json').read_text())
    notes = migration_notes()
    sections = [defaultdict(list) for _ in range(4)]
    for version in ('8.6.3','additional','8.5.3'):
        data=json.loads((REFERENCE/f'renpy-{version}.json').read_text())
        for topic, rows in data.items():
            title, default, guide = topics[topic]
            for row in rows:
                raw,kind=row[:2]
                signature=row[2] if len(row)>2 else raw
                params=row[3] if len(row)>3 else []
                more=row[4] if len(row)>4 else []
                context=row[5] if len(row)>5 else ''
                if version=='8.6.3':
                    context=contexts.get(kind,{}).get(raw,'')
                name=signature if kind=='screen-property' and signature else raw
                bucket=0 if kind in ('function','class','method','exception','attribute','property') else 1 if kind in ('var','cmdoption','envvar') else 2
                if version=='8.5.3':
                    bucket=3
                key=title,guide
                route=destination(topic,name,default,context)
                item=dict(name=name, role=kind.replace('-',' '), sig=signature or name, fields=params+more)
                if kind=='cmdoption' and signature:
                    item['fields']=re.findall(r'<([^>]+)>',signature)
                if context:
                    item['context']=context
                if raw!=name:
                    item['key']=raw
                if more:
                    item['extra']=more
                target=aliases.get(name)
                status='Manual review'
                if name in platforms:
                    target='platform.is_target'
                    route=native[target][0]
                    status='Converted flag'
                    item.update(target=f'platform.is_target("{platforms[name]}")',detail='Import replaces the flag with a Boolean target check. Mobile covers iOS and Android. The web flag does not provide browser scripting.')
                elif name in INITIALIZERS:
                    status='Extension mapping' if topic=='achievement' and name!='achievement.register' else 'Initialization'
                    label,route,detail=INITIALIZERS[name]
                    item.update(target=label,detail=detail)
                    if label in specs:
                        target=label
                elif name.startswith('MusicRoom.'):
                    member=name.replace('MusicRoom.','room.')
                    if member in imported:
                        status='Playlist button'
                        record,detail=imported[member]
                        action=pages['import/media']['examples'][int(record.split('=')[1])]
                        route='audio/room?example=3'
                        item.update(target='Button.pressed',detail=detail+' '+action['destination'])
                    else:
                        status='Room member'
                        route,detail=native[member]
                        item.update(target=member,detail=detail)
                elif name.startswith('Gallery.') and name.replace('Gallery.','album.') in imported:
                    status='Imported gallery'
                    route='extras/cg'
                    entry=imported[name.replace('Gallery.','album.')]
                    ex=pages['import/gallery']['examples'][int(entry[0].split('=')[1])]
                    item.update(detail=entry[1]+' '+ex['destination'])
                elif name in STATEMENTS:
                    label,route,detail=STATEMENTS[name]
                    status='Direct statement'
                    item.update(target=label,detail=detail)
                    if name=='renpy.fetch':
                        item['accepted']=['url','method','data','json','content_type','timeout','result','params','headers']
                elif target:
                    status='Converted name'
                    if target in HELPERS:
                        status='Generated helper'
                        route=HELPERS[target]
                        detail=imported[target][1]
                    else:
                        route,detail=ACTION_READERS.get(target) or native[target]
                    item.update(target=target,detail=detail)
                elif kind=='screen-property':
                    status='Control review'
                    widget=next((demo for demo in pages['import/widgets']['examples'] if demo['title']==context.lower()),None)
                    extra=clean(widget['destination']) if widget else 'Static values may become Inspector settings.'
                    item['detail']='Check '+(context or 'the module')+' in the converted scene. '+extra+' Inspect bindings for values that change during play.'
                elif kind=='style-property' or topic=='gui':
                    status='Theme review'
                    item['detail']='Supported values become native theme items, layout settings or bindings. Inspect overrides on the individual Control before changing the shared resource.'
                elif kind=='transform-property' and name in specs['Transform']:
                    status='Native transform field'
                    item['target']='Transform · '+name
                    target='Transform'
                    route,item['detail']=native.get(name,('motion/transforms?example=0','Change alpha from zero for invisible to one for fully opaque.'))
                elif kind=='text-tag':
                    pattern=r'\{'+re.escape(name)+(r'(?=[}=:])' if name!='#' else '')
                    match=next(((term,value) for term,value in native.items() if re.search(pattern,term)),None)
                    if match:
                        status='Text markup'
                        term,(route,detail)=match
                        item.update(target=term,detail=detail)
                elif name in imported and (kind in ('function','class','method') or topic=='screen_actions'):
                    src=imported[name][0].split('?')[0]
                    if src in DESTINATIONS:
                        route=destination(src,name,DESTINATIONS[src])
                        if name in native and not conversion(name):
                            route=native[name][0]
                        status='Inspect conversion'
                        example=pages[src]['examples'][int(imported[name][0].split('=')[1])]
                        item['detail']=clean(example.get('destination') or example['rows'][1][1])
                elif name in native and not conversion(name) and kind in ('function','class','method') and (name in specs or name.startswith('renpy.')):
                    route,detail=native[name]
                    status='Native counterpart'
                    item.update(detail=detail,target=name)
                elif topic in ('web','iap','downloader','updater','android','cdd','cds','custom_text_tags','editor'):
                    status='Native implementation needed'
                if name in specs and not target and kind in ('function','class','method') and topic not in ('achievement','rooms'):
                    target=name
                if target in specs:
                    item.update(options='#'+service_links[target],accepted=specs[target])
                if name=='renpy.music.register_channel':
                    item['accepted']=['name','mixer','loop']
                if name=='renpy.add_layer':
                    item['accepted']=['layer','above','below','menu_clear','sticky']
                effect=visuals.get(name,visuals.get(name.split('.')[-1].removesuffix('Matrix').lower()))
                if topic in ('matrixcolor','im') and effect in native:
                    route,detail=native[effect]
                    item.update(target=effect,detail='Inspect the generated image declaration. '+detail+' Compare the result on the original image. Use a ShaderMaterial for exact per-image math.')
                    status='Visual adaptation'
                if name in ('im.matrix.opacity','OpacityMatrix'):
                    route='motion/transforms?example=0'
                    item.update(target='alpha',detail='Set alpha on the visual transform. Multiply in the original order when combining it with other color operations.')
                    status='Visual adaptation'
                if name in ('Attribute','Condition','ConditionGroup','LayeredImage'):
                    status='Literal registration'
                    item.update(target='layeredimage',detail='Place literal parts in a list or tuple. The importer creates an editable layeredimage block. Supply name for generated part names and use an explicit image to bypass formatting.')
                if name in ('Scroll','XScrollValue','YScrollValue'):
                    status='Converted scroll binding'
                    route='stage/viewport'
                    item.update(detail='Locate the ScrollContainer in the module. Bind the horizontal or vertical offset of that instance. Keep the referenced viewport ID unique.')
                if name.startswith('build.'):
                    status='Export preset'
                    item['detail']='Recognized packaging rules are reported for review. Reapply the intended file selection and platform in the Godot export preset.'
                if name in ('config.auto_image_alt','config.auto_screenreader_voicing'):
                    route='input/access'
                if name=='renpy.get_tts_voices':
                    status='Controller adaptation'
                    route='input/access?example=2'
                    item.update(target='DisplayServer.tts_get_voices_for_language',
                                detail='Rebuild the selector in the menu controller. Query the device at run time for the requested language. Store the selected voice ID and handle an empty list.',
                                sample=pages['input/access']['examples'][2]['code'])
                if name=='config.add_to_special_directories':
                    route='editor/assets'
                    item.update(target='Registered media', detail='This source option expands the folders searched for bare filenames. Check the imported asset mapping for duplicate names. Register the intended clip in the game and refer to its exact asset name. For example, if the rain recording is registered as rain.ogg, use the line below.', sample='play sound "rain.ogg"')
                if name=='renpy.call_screen':
                    item.update(sample='call screen crossing\nset route = _return', detail='Register crossing in Modules. Connect the Buttons to a method that submits the answer to the active screen wait.')
                if name in ('renpy.show','renpy.input'):
                    item['sample']={'renpy.show':'show dot happy at center\ninvoke stage.show("pip", zorder=1)',
                                    'renpy.input':'invoke story.input("Name", length=8) -> name\n"Hello, [name]!"'}[name]
                if version=='8.5.3':
                    status='Earlier source'
                if route.startswith('import/'):
                    raise ValueError('Circular migration link for '+name)
                item.update(status=status,route=route)
                item.update(notes.get((topic,context+'>'+name), notes.get((topic,name), {})))
                sections[bucket][key].append(item)
    labels=['Calls, classes and members','Settings, variables and commands','Properties, text tags and shaders','Earlier names from 8.5.3']
    tips=['The original signatures help you read an existing project. Follow each destination to see how to write the corresponding behavior in RenDot.',
          'Find the declaration or command first. Check the generated resources, then configure the corresponding native setting. Defaults in the original declarations belong to the source.',
          'Matching words in different Controls can have different behavior.',
          'These names or parameter forms occur in the older index. Recheck their purpose before moving to the current project.']
    result=[]
    for label,tip,groups in zip(labels,tips,sections):
        ordered=sorted(groups.items(),key=lambda row:(row[0][0] not in ('Story commands','Configuration','Screen properties'),row[0][0]))
        result.append(card(label,[dict(title=title,guide=guide,items=sorted(items,key=lambda r:(r['name']!='renpy.show',r['name'].lower(),r.get('context','')))) for (title,guide),items in ordered],tip))
    return result


def decorators_card(pages):
    sections=[]
    examples=pages['writing/decorators']['examples']
    for key,file,constant in [('Motion','syntax','KINETIC_DEFAULTS'),('Appearance','visual_style','DEFAULTS')]:
        items=[]
        for name,params in table('extensions/text_decorators/'+file,constant).items():
            idx=next(i for i,e in enumerate(examples) if e['tab'].lower().replace(' ','_')==name)
            fields=[field+'='+ (json.dumps(value,ensure_ascii=False) if isinstance(value,str) else str(value)) for field,value in params.items()]
            items.append(dict(name=name,role='Decorator',fields=fields,sig='decorate '+name+'('+', '.join(fields)+')',
                              detail=examples[idx]['hint'],route='writing/decorators?example='+str(idx)))
        sections.append(dict(title=key,items=items))
    return card('Text decorators',sections,'Enable the text decorator extension. Duration, interval and radius must be positive.')


def filters_card(native):
    groups=defaultdict(list)
    for name,label,params in visual_filters():
        route,detail=native[name]
        groups[route.split('?')[0]].append(dict(name=name,context=label,fields=params,role='Effect',route=route,detail=detail))
    return card('Filter parameters',[dict(title=route.split('/')[1].title(),items=items) for route,items in groups.items()],
                'Use either the public name or its raw key in the parameters dictionary of filters.enable. Both address the same value. Numeric ranges include both ends. Choices accept the displayed name or its zero-based index. An effect without extra fields uses the shared strength.')


def tool_cards(native):
    groups=defaultdict(list)
    for tool in json.loads((ADDON/'extensions/localization_mcp/catalog.json').read_text())['tools']:
        name=tool['name']
        route,detail=native[name]
        groups[name.split('_')[1]].append(dict(name=name,fields=mcp_fields(tool['inputSchema']),role='MCP request',detail=detail,route=route))
    return [card('Tool inputs',[dict(title=key.title(),items=items) for key,items in sorted(groups.items())],
                 'Dots lead into an object. Brackets mark entries in an array. Required fields apply within their parent object. These previews send no requests.')]


def add_indexes(pages):
    native=owners(pages)
    imported=owners(pages,True)
    aliases,services=registrations()
    specs=fields()
    if missing := services-specs.keys():
        raise ValueError('Missing service fields '+str(missing))
    catalog=native_cards(pages,native,imported,services,specs)
    catalog[3]['migration']=True
    catalog.append(decorators_card(pages))
    defaults=native_defaults(specs)
    for example in catalog:
        for group in example['sections']:
            for item in group['items']:
                if item['name'] in defaults:
                    item['defaults']=defaults[item['name']]
    service_links=by_name(catalog,'data/services')
    legacy=source_cards(pages,native,imported,aliases,specs,service_links)
    for example in legacy:
        for group in example['sections']:
            for item in group['items']:
                target=aliases.get(item['name'],item.get('target'))
                if target in defaults:
                    item['defaults']=defaults[target]
    source_links=by_name(legacy[:3],'import/lookup')
    for j,section in enumerate(legacy[2]['sections']):
        for k,item in enumerate(section['items']):
            if item['role']=='screen property':
                source_links.setdefault('widget.'+item['context'].lower(),address('import/lookup',2,j,k))
    link_imports(pages,native,imported,aliases,source_links,service_links)
    methods,properties=scripts()
    properties.sort(key=lambda g:'runtime/game_config.gd' not in g['path'])
    apply_settings(legacy,properties,native)
    # Lessons use script aliases for preloaded scripts without a class_name.
    filenames={group['title'].split(' · ')[-1]:group for group in methods}
    parents={'runtime/player.gd':'runtime/program_player.gd','runtime/story_state.gd':'runtime/program_runner.gd'}
    for section in methods:
        rel=section['title'].split(' · ')[-1]
        stem=rel.split('/')[-1].split('.')[0]
        prefix=section['title'].split(' · ')[0] if ' · ' in section['title'] else ''.join(p.title() for p in stem.split('_'))
        for item in section['items']:
            names=[prefix]
            if stem=='story_input':
                names.append(stem)
            if '.' in item['name'] and item['name'] in native:
                item['qualified']=item['name']
                item['route'],item['detail']=native[item['name']]
                continue
            if rel in parents:
                child=filenames[parents[rel]]
                if not any(other['name']==item['name'] for other in child['items']):
                    names.append('ProgramPlayer' if rel=='runtime/player.gd' else 'ProgramRunner')
            for owner in names:
                qualified=owner+'.'+item['name']
                if qualified in native:
                    item['qualified']=qualified
                    item['route'],item['detail']=native[qualified]
                    break
    methods.sort(key=lambda g:'runtime/story_session.gd' not in g['path'])
    apply_controls(legacy,properties,methods)
    for group in legacy[2]['sections']:
        for item in group['items']:
            if item.get('context')=='Button' and item['name']=='action':
                item['sample']='Bridge.pressed → Crossing.choose("bridge")'
                item['detail']='Check the generated Action Expression for the old answer. In a custom module connect pressed to a method that checks the screen wait, then submits that answer. Remove the converted action before connecting a replacement.'
    inserts={}
    def insert(after,route,title,goal,examples):
        sibling=pages[after]
        for i,demo in enumerate(examples):
            demo['id']=route+'.'+str(i)
            for section_index,section in enumerate(demo['sections']):
                for item_index,item in enumerate(section['items']):
                    target=item.get('route',section.get('route'))
                    if target.split('?')[0] not in pages:
                        raise ValueError('No native lesson for '+target)
                    if not target.startswith('import/') and '?example=' in target and route!='import/lookup':
                        lesson,index=target.split('?example=')
                        example=pages[lesson]['examples'][int(index)]
                        if 'qualified' in item or item['role']=='Decorator' or item['name'] in (example.get('title'),example.get('tab')) or any(t[0].split('(')[0]==item['name'] for t in example.get('terms',[])):
                            example.setdefault('fieldLink','#'+address(route,i,section_index,item_index))
        inserts[after]=(route,dict(title=title,goal=goal,chapter=sibling['chapter'],icon=sibling['icon'],notes=[],tip='',examples=examples))
    insert('import/scope','import/lookup','From Ren’Py to RenDot',
           'Find a name from 8.6.3 and follow it into a native lesson. A converted name identifies a rewrite rule. Check the import report for the actual arguments used in your project. Manual review means the index cannot confirm an automatic conversion.',legacy)
    insert('data/invoke','data/services','Service and expression arguments',
           'Use `invoke` for a service that waits for a reply. Use a value expression inside `set` for an immediate result. Search for a name and a field together, such as `story.input.multiline`.',catalog)
    insert('godot/player','godot/api','GDScript methods and signals',
           'Trace a declaration in the installed RenDot add-on. The list includes internal methods, nested classes and callbacks. Only explicitly registered operations are callable from a story.',
           [card('Scripts',methods,'Read the types, defaults and return value before connecting a signal or calling a method from GDScript.')])
    insert('gui/modules','gui/inspector','Exported properties',
           'Find the script on your node or resource. A declaration shows the starting value. Your saved scene or resource can override it. “Stored data” is saved by Godot without an editable Inspector field.',
           [card('Nodes and resources',properties,'Search for a script and property together, such as control_binding.text_expression. The link under each script opens its lesson. Fields that preserve a converted layout lead to the migration guide.')])
    insert('tools/project','tools/fields','MCP request fields',
           'Inspect the input schema for a RenDot tool before preparing a request. The linked examples explain when to use it.',tool_cards(native))
    insert('effects/animate','effects/fields','Filter settings and shaders',
           'Look up a story parameter or trace its visual implementation. Story options use the public effect name. Uniforms belong to the Godot material.',
           [filters_card(native),card('Shader functions and uniforms',list(shader_groups()),'Open a Godot source file to trace how a material uses its uniforms. The file path and line identify each declaration. Functions in an include run inside the shader that uses it. For a story call use the filter parameters above.')])
    result={}
    for name,page in pages.items():
        result[name]=page
        if name in inserts:
            route,entry=inserts[name]
            result[route]=entry
    return result
