"""Inspect the active scene in a disposable Blender process. Never save the source."""
import argparse
import json
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from backdrop import pixel


def geometry(obj, deps):
    evaluated = obj.evaluated_get(deps)
    data = evaluated.to_mesh()
    bm = bmesh.new()
    try:
        bm.from_mesh(data)
        world = evaluated.matrix_world
        bounds = [world @ Vector(v) for v in evaluated.bound_box]
        stats = {
            'name': obj.name,
            'faces': len(bm.faces),
            'triangles': sum(len(f.verts) - 2 for f in bm.faces),
            'loose_vertices': sum(not v.link_edges for v in bm.verts),
            'loose_edges': sum(e.is_wire for e in bm.edges),
            'boundaries': sum(e.is_boundary for e in bm.edges),
            'overused_edges': sum(len(e.link_faces) > 2 for e in bm.edges),
            'winding_conflicts': sum(e.is_manifold and not e.is_contiguous for e in bm.edges),
            'tiny_faces_local': sum(f.calc_area() < 1.e-12 for f in bm.faces),
            'mirrored': world.to_3x3().determinant() < 0,
            'unassigned_faces': sum(f.material_index >= len(data.materials)
                                    or not data.materials[f.material_index] for f in bm.faces),
            'uv_maps': list(data.uv_layers.keys()),
            'bounds_m': [[min(v), max(v)] for v in zip(*bounds)],
        }
        return stats
    finally:
        bm.free()
        evaluated.to_mesh_clear()


def landmarks(scene, entries):
    rows = []
    for item in entries:
        cam = scene.objects[item['camera']]
        u, v, depth = pixel(scene, cam, item['world'])
        a, b = item['pixel']
        rows.append(dict(item, observed=[u, v], depth=depth,
                         error_px=((u-a)**2 + (v-b)**2)**.5,
                         in_clip=cam.data.clip_start < depth < cam.data.clip_end))
    return rows


def inspect(scene, anchors):
    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    objs = [o for o in scene.objects if o.name in bpy.context.view_layer.objects]
    shapes = [geometry(o, deps) for o in objs if o.type == 'MESH']
    return {
        'scene': scene.name, 'frame': scene.frame_current,
        'frame_size': [scene.render.resolution_x, scene.render.resolution_y],
        'cameras': [o.name for o in objs if o.type == 'CAMERA'],
        'effects': [e.name for e in scene.compositor_effects],
        'external_images': [i.name for i in bpy.data.images if i.source == 'FILE' and not i.packed_file],
        'libraries': [lib.name for lib in bpy.data.libraries],
        'invalid_object_drivers': [[o.name, fc.data_path] for o in objs if o.animation_data
                                   for fc in o.animation_data.drivers if not fc.driver.is_valid],
        'anchors': landmarks(scene, anchors),
        'meshes': shapes, 'triangles': sum(m['triangles'] for m in shapes),
    }


def main(args):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('new_directory', type=Path)
    parser.add_argument('--anchors', type=Path)
    parser.add_argument('--render', action='append', default=[], metavar='CAMERA')
    parser.add_argument('--percent', type=int, default=25)
    parser.add_argument('--samples', type=int, default=8)
    parser.add_argument('--frame', type=int)
    ns = parser.parse_args(args)
    if not bpy.app.background or not 1 <= ns.percent <= 100 or ns.samples < 1:
        parser.error('Run in background mode with a valid percentage and sample count')
    scene = bpy.context.scene
    if ns.frame is not None:
        scene.frame_set(ns.frame)
    marks = json.loads(ns.anchors.read_text(encoding='utf-8')) if ns.anchors else []
    report = inspect(scene, marks)
    out = ns.new_directory.resolve()
    out.mkdir()
    (out / 'scene.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print('Scene', report['scene'], len(report['meshes']), 'meshes', report['triangles'], 'triangles')
    for index, name in enumerate(ns.render):
        if name not in report['cameras']:
            raise ValueError(f'Unknown camera {name}. Available {report["cameras"]}')
        scene.camera = scene.objects[name]
        scene.render.engine = 'CYCLES'
        scene.cycles.device = 'CPU'
        scene.cycles.samples = ns.samples
        scene.render.resolution_percentage = ns.percent
        scene.render.image_settings.file_format = 'PNG'
        scene.render.filepath = str(out / f'view-{index:02}.png')
        bpy.ops.render.render(write_still=True)


if __name__ == '__main__':
    main(sys.argv[sys.argv.index('--') + 1:])
