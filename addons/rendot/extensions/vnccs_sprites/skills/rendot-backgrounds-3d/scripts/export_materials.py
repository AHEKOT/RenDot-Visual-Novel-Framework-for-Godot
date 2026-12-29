"""Copy self-contained materials from an open source blend into a new library."""
import sys
from pathlib import Path

import bpy


def portable(mat):
    tree = mat.node_tree
    if not tree or mat.animation_data or tree.animation_data or mat.library:
        return False
    # Require independent shader graphs. An implicit Generated coordinate is fine.
    for node in tree.nodes:
        if node.type in {'TEX_IMAGE', 'GROUP', 'OBJECT_INFO', 'ATTRIBUTE', 'UVMAP',
                         'VERTEX_COLOR', 'SCRIPT', 'TEX_ENVIRONMENT', 'OUTPUT_AOV'}:
            return False
        if getattr(node, 'object', None):
            return False
    return any(n.type == 'OUTPUT_MATERIAL' and n.inputs['Surface'].is_linked for n in tree.nodes)


def main(destination):
    target = Path(destination).resolve()
    index = target.with_suffix('.txt')
    if target.suffix != '.blend' or target.exists() or index.exists():
        raise ValueError('Supply an unused .blend destination and matching .txt path')
    items = {m for m in bpy.data.materials if portable(m)}
    if not items:
        raise ValueError('No independent materials found')
    names = sorted(m.name for m in items)
    bpy.data.libraries.write(str(target), items, fake_user=True, compress=True)
    with bpy.data.libraries.load(str(target)) as (source, _):
        if sorted(source.materials) != names or source.images or source.objects:
            raise RuntimeError('Unexpected library dependencies or missing materials')
    index.write_text('\n'.join(names) + '\n', encoding='utf-8')
    print(f'Exported {len(names)} materials')


if __name__ == '__main__':
    main(sys.argv[sys.argv.index('--') + 1])
