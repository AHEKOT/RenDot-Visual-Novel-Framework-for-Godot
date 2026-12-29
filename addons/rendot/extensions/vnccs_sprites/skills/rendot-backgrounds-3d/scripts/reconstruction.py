"""Blender bridge for a staged RenDot 2D background. Run in an isolated Blender file."""
import json
from pathlib import Path

import bpy
from mathutils import Vector
from mathutils.geometry import normal

import backdrop as bg


def begin(manifest, *, eye, target, focal_px, principal=None, roll=0.0):
    """Set up a matched shot in the original pixel coordinates. Reference zero is primary."""
    path = Path(manifest).resolve()
    data = json.loads(path.read_text(encoding="utf-8"))
    images = []
    for i, entry in enumerate(data["images"]):
        image = bg.reference(path.with_name(f"source_{i}.png"))
        if tuple(image.size) != (entry["width"], entry["height"]):
            raise ValueError(f"Reference {i} changed size")
        image.use_fake_user = True
        images.append(image)
    scene = bg.new_scene(data["world"], *images[0].size)
    cam = bg.camera(scene, "Match", eye, target, focal_px, principal, roll)
    cam.data.show_background_images = True
    plate = cam.data.background_images.new()
    plate.image = images[0]
    plate.alpha = .5
    return scene, cam, images


def unlit(name, color="ffffff", image=None):
    """glTF unlit paint. Supply either an sRGB color or an opaque image."""
    mat = bpy.data.materials.new(name)
    graph = mat.node_tree
    graph.nodes.clear()
    out = graph.nodes.new("ShaderNodeOutputMaterial")
    if image is None:
        source = graph.nodes.new("ShaderNodeRGB")
        source.outputs[0].default_value = bg.rgb(color)
    else:
        source = graph.nodes.new("ShaderNodeTexImage")
        source.image = image
        source.extension = 'EXTEND'
    source.location.x = -320
    graph.links.new(source.outputs[0], out.inputs["Surface"])
    return mat


def solid(scene, cam, group, name, outline, origin, normal_to_plane, thickness, base, paint=None):
    """Intersect a simple pixel contour with a measured plane. Extrude away from the eye."""
    if len(outline) < 3 or thickness <= 0 or len({tuple(p) for p in outline}) != len(outline):
        raise ValueError("Use distinct corners and positive thickness")
    front = [bg.on_plane(scene, cam, p, origin, normal_to_plane) for p in outline]
    direction = normal(front)
    if direction.length < .99:
        raise ValueError("Degenerate contour")
    if direction.dot(cam.matrix_world.translation - front[0]) < 0:
        front.reverse()
        direction.negate()
    n = len(front)
    points = front + [p - thickness * direction for p in front]
    center = sum(points, Vector()) / (2 * n)
    faces = [tuple(range(n)), tuple(reversed(range(n, 2 * n)))]
    for i in range(n):
        j = (i + 1) % n
        faces.append((i, i + n, j + n, j))
    obj = bg.mesh(group, name, center, [p - center for p in points], faces, base)
    if paint is not None:
        bg.project(scene, cam, obj, paint, [0])
    return obj


def export(scene, manifest):
    """Write only this scene's visible, renderable objects. Keep the Blender source separate."""
    if scene != bpy.context.scene or bpy.context.mode != 'OBJECT':
        raise ValueError("Activate the reconstruction scene in Object Mode")
    objects = [obj for obj in bpy.context.visible_objects if not obj.hide_render]
    cameras = [obj for obj in objects if obj.type == 'CAMERA']
    if scene.camera not in cameras or not any(obj.type == 'MESH' for obj in objects):
        raise ValueError("Include a visible active camera and geometry")
    if scene.render.pixel_aspect_x != scene.render.pixel_aspect_y:
        raise ValueError("Use square pixels")
    path = Path(manifest).resolve()
    output = path.with_name("candidate.glb")
    staged = path.with_name("exporting.glb")
    # glTF perspective cameras lack a principal point. Preserve Blender's film gate.
    lenses = {}
    for cam in cameras:
        c = cam.data
        if c.type != 'PERSP' or c.sensor_fit != 'HORIZONTAL' or "rendot_lens" in cam:
            raise ValueError(f"Use a horizontal perspective camera without reserved rendot_lens data: {cam.name}")
        lenses[cam] = [c.sensor_width / c.lens, c.shift_x, c.shift_y, c.clip_start, c.clip_end]
    try:
        for cam, lens in lenses.items():
            cam["rendot_lens"] = lens
        with bg.without_contacts(slot.material for obj in objects for slot in obj.material_slots):
            result = bpy.ops.export_scene.gltf(
                filepath=str(staged), export_format='GLB', use_active_scene=True,
                use_visible=True, use_renderable=True, export_cameras=True, export_lights=True,
                export_extras=True, export_apply=True, export_animations=False, export_yup=True)
        if 'FINISHED' not in result:
            raise RuntimeError("glTF export failed")
        staged.replace(output)
    finally:
        for cam in lenses:
            if "rendot_lens" in cam:
                del cam["rendot_lens"]
    return output
