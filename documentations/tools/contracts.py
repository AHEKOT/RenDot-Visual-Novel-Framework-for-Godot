"""Read native parameter inventories without importing or executing the game."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ADDON = ROOT.parent / 'addons/rendot'
REFERENCE = ROOT / 'reference'


def source(path):
    return (ADDON / (path + '.gd')).read_text()


def table(path, name):
    """Literal string lists and dictionaries shared by the compiler and player."""
    body = source(path).split('const ' + name + ' := ', 1)[1]
    close = {'{': '}', '[': ']'}[body[0]]
    text = body.split('\n' + close, 1)[0] + '\n' + close if body[0] == '{' and '}' not in body.splitlines()[0] else body.splitlines()[0]
    text = text.replace('SET:', '"music.set_audio_filter":')
    return json.loads(re.sub(r',\s*([}\]])', r'\1', text))


def split_fields(value):
    """Split at top-level commas, retaining literal defaults and nested types."""
    result, start, depth = [], 0, 0
    for token in re.finditer(r'''"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|[][(){},]''', value):
        part = token[0]
        if part in '[({':
            depth += 1
        elif part in '])}':
            depth -= 1
        elif part == ',' and depth == 0:
            result.append(value[start:token.start()].strip())
            start = token.end()
    if value[start:].strip():
        result.append(value[start:].strip())
    return result


def field_name(field):
    return re.split(r'\s*[:=]', field, 1)[0].strip().lstrip('*')


def registrations():
    api = source('language/native_api')
    aliases = table('language/native_api', 'SOURCE_NAMES')
    names = set(aliases.values()) | set(table('language/native_api', 'SHARED'))
    names.update(table('runtime/visual_filter_calls', 'PARAMETERS'))
    names.update(table('extensions/vnccs_flow/state', 'NAMES'))
    names.update(re.findall(r'"([\w.]+)"', api.split('Flow.NAMES + [')[1].split(']')[0]))
    return aliases, names


def fields():
    # These are field inventories, not a promise that every argument is optional
    # or that a positional input may also be passed by keyword.
    result = {}
    for path, key in [
        ('language/native_api', 'SHARED'), ('language/text_tags', 'PARAMETERS'),
        ('language/compound_transition', 'PARAMETERS'), ('language/call_contracts', 'COMPOSITIONS'),
        ('runtime/stage_calls', 'PARAMETERS'), ('runtime/audio_clip', 'PLAY_ARGUMENTS'),
        ('runtime/visual_filter_calls', 'PARAMETERS'), ('runtime/audio_filters', 'PARAMETERS'),
        ('runtime/mixer_actions', 'FIELDS'), ('runtime/replay_scope', 'PARAMETERS'),
        ('runtime/transition_geometry', 'FIELDS'),
    ]:
        result.update(table(path, key))
    for name, path, key in [
        ('story.input', 'runtime/input_request', 'PARAMETERS'), ('story.menu', 'language/menu_contract', 'KEYS'),
        ('ui.adjustment', 'runtime/ui_adjustments', 'PARAMETERS'), ('story.rollback', 'runtime/rollback_request', 'FIELDS'),
        ('Scroll', 'runtime/scroll_values', 'FIELDS'), ('Movie', 'runtime/movie_options', 'FIELDS'),
        ('MusicRoom', 'runtime/music_room', 'OPTIONS'), ('Swing', 'runtime/swing_transition', 'FIELDS'),
        ('Transform', 'language/native_compiler', 'ATL_PROPERTIES')
    ]:
        result[name] = table(path, key)
    result['Transform'] = ['child'] + result['Transform']
    result['Rollback'] = result['story.rollback']
    result['story.input'].append('show_*')
    result.update({'random.' + k: v for k, v in table('runtime/story_random', 'PARAMETERS').items()})
    for scope, keys in {'Variable':['name'], 'ScreenVariable':['name'], 'LocalVariable':['name'],
                        'Field':['object','field'], 'Dict':['dict','key']}.items():
        for op, extra in {'Set':['value'], 'Toggle':['true_value','false_value'], 'Increment':['amount'],
                          'Cycle':['values','reverse','loop']}.items():
            result[op + scope] = keys + extra
        result[scope + 'Value'] = keys + ['range','min','max','offset','max_is_zero','step','force_step','action']
    for name in table('runtime/state_actions','MEMBERSHIP'):
        result[name] = ['set','value']
    for line in (REFERENCE/'arguments.txt').read_text().splitlines():
        if not line or line.startswith('#'):
            continue
        keys, _, spec = line.partition(' ')
        for name in keys.split(','):
            result[name] = spec.split()
    result['Gallery.make_button'] += table('runtime/gallery','BUTTON_PLACEMENT')
    return result


def clean(text):
    return ' '.join(re.sub(r'\[([^\]]+)\]\([^)]*\)',r'\1',text).replace('`','').split())


def gd_declarations(path):
    """Inspect script declarations only. Never load editor code, games or providers."""
    lines = path.read_text().splitlines()
    classes, comments = [], []
    for offset, raw in enumerate(lines):
        line = raw.strip()
        if line.startswith('##'):
            comments.append(line[2:].strip())
            continue
        comment = ' '.join(comments)
        comments.clear()
        if not line or line.startswith('#'):
            continue
        indent = len(raw) - len(raw.lstrip())
        while classes and classes[-1][0] >= indent:
            classes.pop()
        cls = re.match(r'class (\w+)\b', line)
        if cls:
            classes.append((indent, cls[1]))
            continue
        method = re.match(r'(?:@abstract |static )?(func|signal) (\w+)\b', line)
        prop = re.match(r'@export\w*\b.*?\bvar (\w+)',line)
        if not (prop or method):
            continue
        fields = []
        if prop:
            name = prop[1]
            role = 'Stored data' if line.startswith('@export_storage') else 'Inspector'
            declaration = line.rstrip(':')
            if declaration.endswith(('{', '[', '(')):
                for continuation in lines[offset+1:]:
                    declaration += '\n' + continuation.strip().rstrip(':')
                    if all(declaration.count(a)==declaration.count(b) for a,b in ('{}','[]','()')):
                        break
        else:
            name = method[2]
            role = 'Signal' if method[1]=='signal' else 'Static method' if line.startswith('static') else 'Method'
            if line.startswith('@abstract '):
                role = 'Abstract method'
            if name.startswith('_') and method[1]=='func':
                role = 'Internal method or callback'
            header = line
            j = offset
            while '(' in header and header.count('(') > header.count(')') and j+1 < len(lines):
                j += 1
                header += ' ' + lines[j].strip()
            # Pick the closing argument list before the return type or inline body.
            signature = re.match(r'(.+?\(.*?\)(?:\s*->\s*[\w.\[\], ]+)?)(?:\s*:|\s*$)',header)
            declaration = signature[1].rstrip() if signature else header
            if '(' in declaration:
                fields = split_fields(declaration[declaration.index('(')+1:declaration.rfind(')')])
        entry = dict(name='.'.join([c[1] for c in classes]+[name]), sig=declaration,
                     role=role, fields=fields, line=offset+1)
        if comment and 'http' not in comment:
            entry['detail'] = clean(comment)
        yield entry


def gd_route(path):
    for prefix,route in (
        ('runtime/story_session','godot/session'), ('runtime/story_method','godot/methods'),
        ('runtime/story_input','input/actions'), ('runtime/input','flow/interaction'),
        ('runtime/playback_settings','editor/playback'), ('runtime/game_config','editor/settings'),
        ('runtime/asset','editor/assets'), ('runtime/character','stage/characters'),
        ('runtime/localized','language/media'), ('runtime/dialogue_translation','language/resources'),
        ('runtime/visual_filter','effects/stack'), ('runtime/stage','stage/show'),
        ('runtime/audio','audio/controls'), ('runtime/music','audio/room'), ('runtime/dialogue_voice','audio/voice'),
        ('runtime/movie','stage/movies'), ('runtime/mouse','input/cursor'), ('runtime/persistent','data/persistent'),
        ('runtime/state','data/declare'), ('runtime/story_random','data/random'), ('runtime/save','data/recovery'),
        ('runtime/world','world/scene'), ('runtime/native_extension','godot/services'), ('runtime','godot/player'),
        ('presentation/native_ui/control_binding','gui/bindings'), ('presentation/native_ui/range','screens/bars'),
        ('presentation/native_ui/scroll','stage/viewport'), ('presentation/native_ui/file','screens/files'),
        ('presentation/native_ui','gui/modules'), ('presentation/visual_filter','effects/stack'),
        ('presentation/atl','motion/time'), ('presentation/movie','stage/movies'),
        ('presentation/text','writing/markup'), ('presentation/story_interaction','godot/interactions'),
        ('presentation','godot/presentation'), ('language/import','import/report'),
        ('language','data/syntax'), ('editor','editor/script'), ('extensions/vnccs_flow','art/flow'),
        ('extensions/vnccs_sprites','art/sprites'), ('extensions/rally','godot/rally'),
        ('extensions/text_decorators','writing/decorators'), ('extensions/localization_mcp','language/agent'),
        ('extensions/development_mcp','tools/project'), ('extensions/kanban','editor/tasks'),
        ('extensions/achievements','extras/achievements'), ('extensions/gallery','extras/cg'),
        ('extensions/endings','extras/endings')):
        if path.startswith(prefix):
            return route
    return 'start/install'


def describe_properties(groups):
    """Match by script and property, since many unrelated nodes export the same name."""
    by_script = {group['path'].removeprefix('res://addons/rendot/').removesuffix('.gd'): group
                 for group in groups}
    for line in (REFERENCE/'properties.txt').read_text().splitlines():
        if not line or line.startswith('#'):
            continue
        key, text, *example = line.split('|')
        if key.startswith('@'):
            group = by_script[key[1:]]
            group.update(route=text, guide=example[0])
            fields = {item['name']: item for item in group['items']}
            continue
        name, _, route = key.partition(' ')
        item = fields[name]
        item['detail'] = text
        if route:
            item['route'] = route
        if example:
            item['sample'] = example[0]


def scripts():
    methods, resources = [], []
    for path in sorted(ADDON.rglob('*.gd')):
        rel = path.relative_to(ADDON).as_posix()
        decl = list(gd_declarations(path))
        class_name = re.search(r'^class_name (\w+)',path.read_text(),re.M)
        title = rel if not class_name else class_name[1] + ' · ' + rel
        for groups, exported in [(methods,False),(resources,True)]:
            items = [r for r in decl if (r['role'] in ('Inspector','Stored data')) == exported]
            if not items:
                continue
            groups.append(dict(title=title, path='res://addons/rendot/'+rel, route=gd_route(rel), items=items))
    describe_properties(resources)
    return methods, resources


def schema_type(value):
    spec=value.get('type','')
    if 'items' in value:
        spec='array of '+schema_type(value['items'])
    if 'enum' in value:
        spec=' | '.join(map(str,value['enum']))
    for key in ('minimum','maximum','exclusiveMinimum','multipleOf','minLength','maxLength',
                'minItems','maxItems','uniqueItems','pattern','default'):
        if key in value:
            spec+=' · '+key+' '+json.dumps(value[key],ensure_ascii=False)
    if value.get('additionalProperties') is False:
        spec+=' · declared keys only'
    return spec


def mcp_fields(schema, parent=''):
    fields = []
    for key, value in schema.get('properties',{}).items():
        full = parent+key
        spec = schema_type(value)
        if key in schema.get("required",[]):
            spec += ' · required'
        if value.get('description'):
            spec += ' · '+clean(value['description'])
        fields.append(full+': '+spec)
        fields.extend(mcp_fields(value,full+'.'))
        while 'items' in value:
            full+='[]'
            value=value['items']
            fields.extend(mcp_fields(value,full+'.'))
    return fields


def shader_groups():
    guides = {}
    for line in (REFERENCE / 'shaders.txt').read_text().splitlines():
        filename, route, guide = line.split('|', 2)
        guides[filename] = (route, guide)
    files=sorted(list(ADDON.rglob('*.gdshader'))+list(ADDON.rglob('*.gdshaderinc')))
    for file in files:
        path = file.relative_to(ADDON).as_posix()
        items = []
        for i, line in enumerate(file.read_text().splitlines(), 1):
            uniform = re.match(r'\s*(?:(?:instance|global) )?uniform \w+ (\w+)', line)
            if uniform:
                items.append(dict(name=uniform[1], sig=line.strip(), role='Shader uniform', line=i, fields=[]))
            method=re.match(r'^(\w+ (\w+)\((.*?)\))\s*\{',line)
            if method:
                items.append(dict(name=method[2],sig=method[1],role='Shader function',line=i,
                                  fields=split_fields(method[3])))
        if items:
            route, guide = guides.get(file.name, (gd_route(path), ''))
            yield dict(title=path, path='res://addons/rendot/'+path, route=route, guide=guide, items=items)


def visual_filters():
    catalog = source('presentation/visual_filters/catalog').split('const FILTERS := {')[1].split('\n}')[0]
    catalog = re.sub(r'Color\(("[^"]*")\)',r'\1',catalog)
    catalog = catalog.replace("Color.BLACK", '"#000000"').replace("Color.WHITE", '"#ffffff"')
    for name, (label, _, options) in json.loads('{' + catalog.strip().rstrip(',') + '}').items():
        specs = []
        for raw, (title, default, *limits) in options.items():
            key = re.sub('[^a-z0-9]+', '_', title.lower().split(' (')[0]).rstrip('_')
            value = 'None' if default is None else json.dumps(default, ensure_ascii=False)
            spec = key + ' = ' + value + ' · ' + title
            if raw != key:
                spec += ' · raw key ' + raw
            if default is None:
                spec += ' · Texture2D path in res:// or None'
            elif isinstance(default, str) and default.startswith('#'):
                spec += ' · #RRGGBB or #RRGGBBAA'
            if len(limits) == 1:
                spec += ' · ' + ', '.join(f'{i} {opt}' for i, opt in enumerate(limits[0]))
            elif limits:
                low, high, step, unit = limits
                spec += f' · {low} to {high}{unit}, editor step {step}'
            specs.append(spec)
        yield name, label, specs


def native_defaults(specs):
    """Use native defaults only when the entire declared argument order agrees."""
    result = {}
    for signature in (REFERENCE / 'native-defaults.txt').read_text().splitlines():
        name, args = signature.removesuffix(')').split('(', 1)
        parts = split_fields(args)
        if [field_name(v) for v in parts] == specs.get(name):
            result[name] = {field_name(v): v.partition('=')[2].strip() for v in parts if '=' in v}
    # These messages spell out the accepted native forms including defaults.
    calls=source('language/call_contracts')
    for name,args in re.findall(r'Use ([\w.]+)\(([^()"]*)\)',calls):
        parts=split_fields(args)
        if '=' in args and [field_name(v) for v in parts]==specs.get(name):
            result[name]={field_name(v):v.partition('=')[2].strip().replace("'",'"') for v in parts if '=' in v}
    def literal(value):
        return json.dumps(value,ensure_ascii=False) if isinstance(value,str) else str(value)
    result['Swing'] = {k:literal(v) for k,v in table('runtime/swing_transition','DEFAULTS').items()}
    result['story.input'] = dict(default='""',allow='None',exclude='"{}"',length='None',with_none='None',
                                 pixel_width='None',screen='"input"',mask='None',copypaste='True',multiline='False')
    result.update({
        'story.checkpoint':dict(data='None',hard='True'),
        'story.call_replay':dict(scope='{}'),
        'story.exit':dict(value='None'),
        'story.menu':dict(screen='"choice"',type='"menu"',interact='True',_layer='None',args='[]',kwargs='{}'),
        'story.rollback':dict(force='False',checkpoints='1',defer='False',greedy='True',label='None',abnormal='True'),
        'storage.save':dict(extra_info='""',extra_json='None'),
        'storage.list_saved_games':dict(regexp='None',fast='False'),
        'storage.list_slots':dict(regexp='None'),
        'storage.newest_slot':dict(regexp='None'),
        'storage.shared':dict(save_on_quit='False'),
        'storage.shared_get':dict(fallback='None'),
        'ui.change_language':dict(force='False',rebuild='False'),
        'ui.get_screen':dict(layer='None',tag_only='False'),
        'ui.get_screen_variable':dict(screen='None',layer='None'),
        'ui.set_screen_variable':dict(screen='None',layer='None'),
        'ui.queue_event':dict(up='False'),
        'MusicRoom':dict(channel='"music"',fadeout='0.0',fadein='0.0',loop='True',single_track='False',shuffle='False',stop_action='None'),
        'MusicRoom.add':dict(always_unlocked='False',action='None'),
        'MusicRoom.Play':dict(filename='None'),
    })
    for name, keys in table('runtime/audio_filters', 'PARAMETERS').items():
        defaults = table('runtime/audio_filters', 'COMB_DEFAULTS' if name == 'audio_filter.comb' else 'DEFAULTS')
        result[name] = {key:literal(defaults[key]) for key in keys if key in defaults}
    for name, keys in specs.items():
        if not name.startswith(('music.', 'sound.')):
            continue
        options = dict(loop='False' if name == 'sound.queue' else 'None',
                       delay='0.0', fadein='0.0', fadeout='0.0', clear_queue='True',
                       default='False', relative_volume='1.0', if_changed='False', tight='None')
        if name not in ('music.set_mixer', 'music.channel_defined'):
            options['channel'] = literal(name.split('.')[0])
        if name.endswith('.set_pan'):
            del options['delay']
        result[name] = {key:options[key] for key in keys if key in options}
    result['audio.voice'] = dict(tag='None')
    result['audio.mixer'] = dict(db='False')
    result['audio.play_effect'] = dict(channel='None')
    result['Movie'] = dict(channel='"movie"',loop='True',size='None',image='None',start_image='None',oversample='1.0',side_mask='False',keep_last_frame='False',group='None')
    return result
