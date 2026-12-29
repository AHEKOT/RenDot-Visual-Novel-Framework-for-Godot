"""Build the handbook or the standalone homepage story using the same RenDot sources."""
from build import ROOT, OUT, assemble
import argparse
import json
import math
import os
import re
import shutil
import subprocess
import tempfile
import struct
import zlib
from pathlib import Path

def texture_table(project, name, width, height, sample):
    """Write shader data with one texel per sample, without resampling the table."""
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    rows = b''.join(b'\0' + bytes(value for x in range(width) for value in sample(x, y))
                    for y in range(height))
    header = struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0)
    (project / (name + '.png')).write_bytes(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header)
        + chunk(b'IDAT', zlib.compress(rows)) + chunk(b'IEND', b''))

def filter_tables(project):
    # 8³ LUTs. The square grid has an unused lower half, so it needs an explicit size.
    def cube(columns, order):
        def texel(x, y):
            rgb = (x % 8, y % 8, x // 8 + (y // 8) * columns)
            if rgb[2] >= 8: return (0, 0, 0, 255)
            return tuple(rgb[k] * 255 // 7 for k in order) + (255,)
        return texel
    texture_table(project, 'cool', 64, 8, cube(8, (1, 2, 0)))
    texture_table(project, 'winter', 32, 32, cube(4, (2, 1, 0)))
    texture_table(project, 'rose', 32, 32, cube(4, (0, 2, 1)))
    texture_table(project, 'lift', 256, 1, lambda x, y: (round((x / 255)**0.48 * 255),) * 3 + (255,))
    texture_table(project, 'deepen', 256, 1, lambda x, y: (round((x / 255)**2 * 255),) * 3 + (255,))
    berry = ['211533','903751','e79573','f5e0bf','ffe6da','668698','8e5e80','faf8e8']
    sea = ['08283d','25657d','e19e67','fde7ae','559f90','64b8c1','abbccc','fdf5d8']
    texture_table(project, 'berry', 8, 1, lambda x, y: bytes.fromhex(berry[x]+'ff'))
    texture_table(project, 'sea', 1, 8, lambda x, y: bytes.fromhex(sea[y]+'ff'))

    # Seamless grayscale material samples. Mid-gray leaves the surface unchanged.
    def ribs(x, y):
        return (round(127.5 + 127.5 * math.cos((x + y) * math.tau / 32)),) * 3 + (255,)
    def pinpoints(x, y):
        tone = 24 if (x - 15.5)**2 + (y - 15.5)**2 < 49 else 148
        return (tone, tone, tone, 255)
    texture_table(project, 'ribbing', 32, 32, ribs)
    texture_table(project, 'pinpoints', 32, 32, pinpoints)

    # Displacement reads R and G as two independent offsets around 0.5.
    def wave(value):
        return round(127.5 * (1.0 + math.sin(value * math.tau / 32)))
    texture_table(project, 'ripples', 256, 256, lambda x, y: (wave(y), wave(x), 128, 255))
    texture_table(project, 'facets', 256, 256, lambda x, y: (8 * (x % 32), 8 * (y % 32), 128, 255))

    # Store distinct alpha, red and brightness masks in the same texture.
    texture_table(project, 'ramps', 256, 256, lambda x, y: (x, y, y, 255 - y))
    texture_table(project, 'bands', 256, 256, lambda x, y: (wave(x), wave(y), 0, wave(x+y)))
    texture_table(project, 'falloff', 8, 256,
                  lambda x, y: (255, 255, 255, 255 - round(max(y - 90, 0) * 0.87)))
    texture_table(project, 'curtain', 256, 256, lambda x, y: (abs(2*x-255),) * 3 + (255,))
    texture_table(project, 'sweep', 256, 256, lambda x, y: ((x+y)//2,) * 3 + (255,))

def prepare(project):
    def source_for(path):
        if path.startswith('addons/rendot/'):
            return ROOT.parent / path
        if args.intro and (ROOT / 'site/intro' / path).is_file():
            return ROOT / 'site/intro' / path
        return ROOT / 'tutorial' / path

    def copy(path):
        target = project / path
        if target.is_file(): return
        source = source_for(path)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
        if target.suffix in {'.gd','.tscn','.gdshader','.gdshaderinc'}:
            script = source.read_text()
            for dep in re.findall(r'res://([\w./-]+\.(?:gd|tscn|tres|gdshader|gdshaderinc|svg|png|ttf))"', script):
                if source_for(dep).is_file():
                    copy(dep)
            for dep in re.findall(r'(?:preload\(|extends |#include )"([\w./-]+\.(?:gd|tscn|tres|gdshader|gdshaderinc))"', script):
                copy(os.path.normpath(Path(path).parent / dep))
    copy('project.godot')
    if args.intro:
        copy('intro.tscn')
        copy('intro.rds')
        for sheet in ['journal', 'trip', 'evening', 'studio', 'indoors']:
            shutil.copyfile(ROOT / 'assets' / (sheet + '.webp'), project / (sheet + '.webp'))
        (project / 'export_presets.cfg').write_text("""[preset.0]
name="Web"
platform="Web"
export_filter="all_resources"
include_filter="intro.rds"
exclude_filter=""
script_export_mode=1

[preset.0.options]
variant/thread_support=false
""")
        return
    filter_tables(project)
    copy('lesson.tscn')
    copy('art.json')
    art = json.loads((project / 'art.json').read_text())
    for sheet in [*art['poses'], *art['locations'], 'props']:
        shutil.copyfile(ROOT / 'assets' / (sheet + '.webp'), project / (sheet + '.webp'))
    for name in {'sprites.png', 'Lora.ttf', 'badge.fnt', 'badge.png', *art['sounds'], *art['movies'], *(k + '.png' for k in art['backgrounds']), *(i['file'] for i in art['sprites'].values())}:
        shutil.copyfile(ROOT / 'assets' / name, project / name)
    (project / 'scenes.json').write_text(json.dumps(assemble(),ensure_ascii=False))
    (project / 'export_presets.cfg').write_text(f'''[preset.0]
name="Web"
platform="Web"
runnable=true
export_filter="all_resources"
include_filter="scenes.json,art.json"
exclude_filter=""
script_export_mode=1

[preset.0.options]
custom_template/release="{args.template.resolve()}"
variant/thread_support=false
html/experimental_virtual_keyboard=false
progressive_web_app/enabled=false
''')

parser=argparse.ArgumentParser()
parser.add_argument('--intro', action='store_true', help='Export the homepage PCK for the handbook Web runtime')
parser.add_argument('template',nargs='?',type=Path,help='Matching web_nothreads_release.zip')
parser.add_argument('--godot',default=os.getenv('GODOT','godot'))
parser.add_argument('--probe',action='store_true')
parser.add_argument('--check-only',action='store_true')
args=parser.parse_args()
if not args.intro and not args.template:
    parser.error('The handbook needs the matching Web export template.')
with tempfile.TemporaryDirectory(prefix='rendot-web-') as folder:
    home=Path(folder)
    game=home/'book'
    game.mkdir()
    prepare(game)
    def run(*extra):
        cmd=[args.godot,'--headless','--audio-driver','Dummy','--path',str(game),'--log-file',str(home/'engine.log'),*extra]
        env=dict(os.environ,HOME=folder,RENDOT_USER_DIR=str(home/'saves'),LANG='en_US.UTF-8')
        result=subprocess.run(cmd,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,timeout=150)
        print(result.stdout,flush=True)
        if result.returncode or 'ERROR:' in result.stdout:
            raise SystemExit(result.returncode or 1)
    run('--editor','--import')
    if args.intro:
        # Import alone does not compile the RenDot story or resolve its first shot.
        run('--quit-after', '3')
        if not args.check_only:
            OUT.mkdir(exist_ok=True)
            run('--export-pack', 'Web', str(OUT/'intro.pck'))
    else:
        if args.probe or args.check_only: run('--','probe')
        if not args.check_only:
            runtime=OUT/'runtime'
            runtime.mkdir(exist_ok=True)
            run('--export-release','Web',str(runtime/'book.html'))
