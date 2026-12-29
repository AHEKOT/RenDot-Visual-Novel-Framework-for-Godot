"""Verify book links and declaration coverage. Pass an unpacked SDK manual to compare the Sphinx index."""
import collections
import csv
import html
import json
from pathlib import Path
import re
import sys
from urllib.parse import parse_qs
import zlib

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'tools'))
from contracts import ADDON, REFERENCE, field_name, fields, registrations, source, table

book = json.loads((ROOT/'dist/book.json').read_text())
reference = {version:json.loads((REFERENCE/f'renpy-{version}.json').read_text())
             for version in ('8.6.3','8.5.3','additional')}


def verify_manual(path):
    header = (path/'objects.inv').read_bytes().split(b'\n',4)
    version = header[2].split()[-1].decode()
    inventory = []
    for line in zlib.decompress(header[-1]).decode().splitlines():
        match = re.fullmatch(r'(.+?) (\S+:\S+) -?\d+ (\S+) .*',line)
        name,kind,url = match.groups()
        if kind in ('std:doc','std:label','std:term'):
            continue
        page,anchor=url.split('#')
        inventory.append((name,kind.split(':')[1],page,anchor.replace('$',name)))
    def visible(text):
        return ' '.join(html.unescape(re.sub('<[^>]*>','',text)).replace('\uf0c1','').split())
    headers={}
    for file in {page for _,_,page,_ in inventory}:
        text=(path/file).read_text()
        for anchor,body in re.findall(r'<dt class="sig [^"]*" id="([^"]+)">(.+?)</dt>',text,re.S):
            args=[visible(v) for v in re.findall('<em class="sig-param">(.*?)</em>',body,re.S)]
            headers[file,html.unescape(anchor)]=(visible(body),args)
    def records(tag):
        return {(row[0],row[1]):row for rows in reference[tag].values() for row in rows}
    current=records('8.6.3')
    previous=records('8.5.3')
    if version=='8.6.3':
        assert set(current)=={(name,kind) for name,kind,_,_ in inventory}
        anchors={(file,a) for _,_,file,a in inventory}
        other=[sig for key,(sig,_) in headers.items() if key not in anchors]
        extra=[row[2] for rows in reference['additional'].values() for row in rows]
        assert not collections.Counter(other)-collections.Counter(extra)-collections.Counter(row[2] for row in current.values() if len(row)>2)
    for name,kind,file,anchor in inventory:
        key=name,kind
        row=previous.get(key,current.get(key)) if version=='8.5.3' else current.get(key)
        assert row, key
        signature,params=headers.get((file,anchor),(name,[]))
        if version=='8.6.3':
            assert (row[2] if len(row)>2 else name)==signature, key
            assert (row[3] if len(row)>3 else [])==params,key
        else:
            names=lambda args:{re.split('[:=]',arg)[0].strip() for arg in args}
            assert not names(params)-names(row[3] if len(row)>3 else []), key
    print(version,len(inventory),'indexed names and declared parameters checked')


def check_target(fragment, native=False):
    assert fragment.startswith('#'),fragment
    target,_,params=fragment[1:].partition('?')
    assert target in book and (not native or not target.startswith('import/')),fragment
    selected={k:int(v[0]) for k,v in parse_qs(params).items()}
    if 'example' in selected:
        demo=book[target]['examples'][selected['example']]
        if 'section' in selected:
            record=demo['sections'][selected['section']]['items'][selected['entry']]
            if 'field' in selected:
                assert record['fields'][selected['field']]
            return record


def entries(route):
    for demo in book[route]['examples']:
        for group in demo['sections']:
            yield from group['items']


def verify_book():
    for route,page in book.items():
        for demo in page['examples']:
            for field in ['optionsLink','fieldLink']:
                if demo.get(field):
                    check_target(demo[field])
            if route.startswith('import/') and route not in ('import/calls','import/lookup'):
                check_target(demo['nativeLink'][0],True)
            for group in demo.get('sections',[]):
                assert group['items']
                for item in group['items']:
                    check_target('#'+item.get('route',group.get('route','')),route=='import/lookup')
                    for field in ['options','inspector','api']:
                        if item.get(field):
                            dest=check_target(item[field],True)
                            if field=='inspector' and item['status']=='Playback setting':
                                assert item['target']==dest['name']
                            if field=='options':
                                assert dest['fields']==item['accepted']
                    for key,fragment in item.get('destinations',{}).items():
                        assert check_target(fragment,True)['name']==key
    compiled=collections.Counter((r.get('key',r['name']),r['role'],r['sig'],tuple(r['fields'])) for r in entries('import/lookup'))
    for version,topics in reference.items():
        for rows in topics.values():
            for row in rows:
                name,kind=row[:2]
                sig=row[2] if len(row)>2 else name
                params=(row[3] if len(row)>3 else [])+(row[4] if len(row)>4 else [])
                if kind=='cmdoption':
                    params=re.findall('<([^>]+)>',sig)
                key=name,kind.replace('-',' '),sig,tuple(params)
                assert compiled[key],(version,key)
                compiled[key]-=1
    aliases,services=registrations()
    mapped={}
    for demo in book['import/calls']['examples']:
        for alias,target,_,href,_,options in demo['rows']:
            mapped[alias]=target
            check_target(href,True)
            check_target(options)
    assert aliases==mapped
    specs={r['name']:r['fields'] for r in entries('data/services')}
    assert services<=specs.keys()
    for name,params in fields().items():
        assert params==specs[name],name
    constructors=set(re.findall(r'"([\w.]+)"',source('language/expressions').split('const CONSTRUCTORS = ')[1].splitlines()[0]))
    assert not constructors-specs.keys()-set(table('language/call_contracts','UNSUPPORTED'))
    for file,key in [('presentation/file_actions','CALLS'),('runtime/dialogue_voice','ACTIONS'),
                     ('presentation/input_values','KINDS'),('language/value_operations','VALUE_METHODS')]:
        assert set(table(file,key))<=specs.keys(),file
    setting_names=table('editor/project_setting_import','FIELDS')
    assert setting_names=={r['name']:r['target'] for r in entries('import/lookup') if r['status']=='Playback setting'}
    for route,pattern in [('godot/api',r'^\s*(?:@abstract\s+|static\s+)?(?:func|signal)\s+\w+'),
                          ('gui/inspector',r'^\s*@export\w*\b.*\bvar\s+\w+')]:
        actual={(g['path'],r['line']) for g in book[route]['examples'][0]['sections'] for r in g['items']}
        expected={('res://addons/rendot/'+p.relative_to(ADDON).as_posix(),i)
                  for p in ADDON.rglob('*.gd') for i,line in enumerate(p.read_text().splitlines(),1)
                  if re.match(pattern,line)}
        assert actual==expected,(actual^expected)
        print(route,len(actual),'declarations')
    for group in book['gui/inspector']['examples'][0]['sections']:
        assert group.get('guide'),group['path']
        for item in group['items']:
            assert item.get('detail'),(group['path'],item['name'])
            assert not item['sig'].rstrip().endswith(('{','[','(')),item['sig']
    tools=json.loads((ADDON/'extensions/localization_mcp/catalog.json').read_text())['tools']
    tool_fields={row['name']:{f.split(':')[0] for f in row['fields']} for row in entries('tools/fields')}
    def keys(obj,path=''):
        if 'items' in obj:
            yield from keys(obj['items'],path+'[]')
        for name,child in obj.get('properties',{}).items():
            key=(path+'.' if path else '')+name
            yield key
            yield from keys(child,key)
    assert tool_fields=={tool['name']:set(keys(tool['inputSchema'])) for tool in tools}
    assert 'renpy.org' not in json.dumps(book).lower()
    print(len(book),'pages,',len(aliases),'import names,',len(services),'services,',len(tools),'tool schemas')


def write_report():
    # Spelling equality is useful for review, but is never an execution test.
    with (ROOT/'dist/parity.csv').open('w',encoding='utf-8-sig',newline='') as output:
        writer=csv.writer(output)
        writer.writerow(['Source topic','Owner','Kind','Source name','Source declaration','Additional documented keys',
                         'Review status','RenDot counterpart','RenDot argument roles','Source arguments without a same-name match (spelling comparison only)',
                         'Migration guidance','Native lesson','Reader location'])
        for i,example in enumerate(book['import/lookup']['examples']):
            for j,section in enumerate(example['sections']):
                for k,item in enumerate(section['items']):
                    source=[field_name(f) for f in item['fields'] if f not in ('/','*','self')]
                    accepted={field_name(f) for f in item.get('accepted',[])}
                    unmatched=[f for f in source if f not in accepted]
                    comparison=', '.join(unmatched) if 'accepted' in item else ('No field comparison' if source else '')
                    uri=f'#import/lookup?example={i}&section={j}&entry={k}'
                    writer.writerow([section['title'],item.get('context',''),item['role'],item['name'],item['sig'],
                        ', '.join(item.get('extra',[])),item['status'],item.get('target',''),
                        ', '.join(item.get('accepted',[])),comparison,
                        ' '.join(filter(None,[item.get('detail'),section.get('guide')])), '#'+item['route'],uri])


if __name__=='__main__':
    for folder in sys.argv[1:]:
        verify_manual(Path(folder))
    verify_book()
    write_report()
