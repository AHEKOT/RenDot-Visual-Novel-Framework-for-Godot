"""Assemble the reader from the hand-written lessons and prepare the Web export."""
import json
import os
import re
from pathlib import Path
import shutil

from indexes import add_indexes

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'dist'

def assemble():
    OUT.mkdir(exist_ok=True)
    for name in ['assets','web']:
        shutil.copytree(ROOT / name, OUT / name, dirs_exist_ok=True, ignore=shutil.ignore_patterns('index.html'))
    version = json.loads((ROOT / 'package.json').read_text())['version']
    if os.getenv('GITHUB_RUN_NUMBER'):
        version += f"+{os.environ['GITHUB_RUN_NUMBER']}.{os.environ['GITHUB_RUN_ATTEMPT']}"
    index = (ROOT / 'web/index.html').read_text()
    (OUT / 'index.html').write_text(index.replace('{{DOCS_VERSION}}', version))
    (OUT / 'version.json').write_text(json.dumps({
        'version': version, 'commit': os.getenv('GITHUB_SHA', 'local'),
    }) + '\n')
    pages = {}
    scenes = {}
    for file in sorted((ROOT / 'lessons').glob('*.json')):
        chapter = json.loads(file.read_text())
        for slug, page in chapter['pages'].items():
            route = page.pop('route', chapter['id'] + '/' + slug)
            if route in pages:
                raise ValueError(route)
            page.update(chapter=chapter['name'], icon=chapter['icon'])
            pages[route] = page
            for i, demo in enumerate(page['examples']):
                demo['id'] = key = route + '.' + str(i)
                if demo.get('kind','story') != 'story':
                    continue
                fields = demo['inputs']
                if demo['code'].startswith('invoke filters.enable(') and '0' in fields.get('strength', []):
                    # Zero is a comparison with the original. A parameter edit ends that comparison.
                    settings = [k for k in fields if k != 'strength']
                    if settings:
                        demo.setdefault('requires', []).append(dict(keys=settings, when={'strength':'0'},
                                                                    set={'strength':fields['strength'][0]}))
                        if i == 0:
                            page['goal'] += ' After a comparison at zero strength, editing another field here restores the starting strength.'
                catalog = demo.get('catalog', {})
                code = demo.get('before','') + demo['code'] + demo.get('after','')
                first, *more = code.split('\nlabel ',1)
                body = demo.get('top','') + 'label start:\n    ' + first.replace('\n','\n    ')
                if more:
                    body += '\nlabel ' + more[0]
                body += '\n    return\n'
                if set(re.findall(r'%([a-zA-Z0-9_]+)%',body + json.dumps(catalog))) != set(fields):
                    raise ValueError(f'Check fields in {key}')
                if demo.get('atlas') or demo.get('panel') or demo.get('track'):
                    kind = next(k for k in ('panel', 'atlas', 'track') if k in demo)
                    scenes[key] = {kind: demo[kind], 'inputs': fields, 'plate': -1, 'listen': False}
                    continue
                scenes[key] = dict(body=body, catalog=catalog, inputs=fields, typing=demo.get('typing',''), history=demo.get('history',''), plate=demo.get('plate',-1),
                                   locale=demo.get('locale',''), speech=bool(demo.get('speech')), listen=bool(demo.get('listen')),
                                   profile=demo.get('profile',''), framing=demo.get('framing',''), inspect=demo.get('inspect',''),
                                   timed=demo.get('timed', 0 if demo.get('reveal') or '{w=' in code or '%wait%' in code else -1))
                if 'performer' in demo:
                    scenes[key]['performer'] = demo['performer']
                if demo.get('inspect') == 'placement' and not demo.get('whole'):
                    # Only the named transform is edited. The lesson describes
                    # the fixed show statement that applies it to the stage.
                    demo['code'] = demo['top'].rstrip()
                elif ('top' in demo and not demo.get('fragment')) or demo.get('whole'):
                    demo['code'] = body.rstrip()
    pages = add_indexes(pages)
    (OUT / 'book.json').write_text(json.dumps(pages, ensure_ascii=False))
    screens = sum('body' not in sample for sample in scenes.values())
    print(f'{len(pages)} lessons, {len(scenes) - screens} script examples, {screens} screen examples')
    return scenes

if __name__ == '__main__':
    assemble()
