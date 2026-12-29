"""Small authoring primitives. Coordinates in metres, pixels measured from top left."""
import math
from pathlib import Path

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector, Matrix

from materials import painted, rgb, shade, without_contacts
from illustration import ink, enable_preview

LIBRARY = Path(__file__).resolve().parents[1] / 'assets' / 'materials.blend'


def append_material(name, library=LIBRARY):
    with bpy.data.libraries.load(str(library), link=False) as (src, dst):
        if name not in src.materials:
            raise KeyError(name)
        dst.materials = [name]
    return dst.materials[0]


def reference(path):
    image = bpy.data.images.load(str(Path(path).resolve()), check_existing=False)
    if min(image.size) <= 0:
        raise ValueError(f'Cannot read {path}')
    image.colorspace_settings.name = 'sRGB'
    image.pack()
    return image


def _link(collection, name, data, at):
    obj = bpy.data.objects.new(name, data)
    collection.objects.link(obj)
    obj.location = at
    return obj


def section(scene, name):
    collection = bpy.data.collections.new(name)
    scene.collection.children.link(collection)
    return collection


def new_scene(name, width, height, sky='99a7bf', strength=.32):
    if width <= 0 or height <= 0:
        raise ValueError('Invalid frame size')
    scene = bpy.data.scenes.new(name)
    bpy.context.window.scene = scene
    scene.unit_settings.system = 'METRIC'
    scene.render.engine = 'CYCLES'
    scene.render.resolution_x, scene.render.resolution_y = width, height
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = 'Standard'
    scene.world = bpy.data.worlds.new(name + ' sky')
    bg = next(n for n in scene.world.node_tree.nodes if n.type == 'BACKGROUND')
    bg.inputs['Color'].default_value = rgb(sky)
    bg.inputs['Strength'].default_value = strength
    return scene


def sunlight(scene, direction, energy=3.14, color='fff1dc', angle=.066):
    data = bpy.data.lights.new('Key', 'SUN')
    data.energy, data.angle, data.color = energy, angle, rgb(color)[:3]
    obj = _link(scene.collection, 'Key', data, (0, 0, 6))
    obj.rotation_euler = Vector(direction).to_track_quat('-Z', 'Y').to_euler()
    return obj


def camera(scene, name, eye, target, focal_px, principal=None, roll=0., clip=(.02, 300.)):
    """Square pixels. The first camera becomes the scene camera. Roll in radians."""
    w, h = scene.render.resolution_x, scene.render.resolution_y
    u, v = principal if principal is not None else (w / 2, h / 2)
    direction = Vector(target) - Vector(eye)
    if not direction.length or focal_px <= 0 or not 0 < clip[0] < clip[1]:
        raise ValueError('Invalid pose, focal length or clip planes')
    data = bpy.data.cameras.new(name)
    data.sensor_fit = 'HORIZONTAL'
    data.sensor_width = 36
    data.lens = 36 * focal_px / w
    data.shift_x, data.shift_y = (w / 2 - u) / w, (v - h / 2) / w
    data.clip_start, data.clip_end = clip
    obj = _link(scene.collection, name, data, eye)
    rotation = direction.to_track_quat('-Z', 'Y').to_matrix() @ Matrix.Rotation(roll, 3, 'Z')
    obj.rotation_euler = rotation.to_euler()
    if scene.camera is None:
        scene.camera = obj
    bpy.context.view_layer.update()
    return obj


def pixel(scene, cam, point):
    q = world_to_camera_view(scene, cam, Vector(point))
    return (q.x * scene.render.resolution_x, (1 - q.y) * scene.render.resolution_y, q.z)


def on_plane(scene, cam, uv, origin, normal):
    """Intersect a perspective ray with a known plane. Supports shifted cameras."""
    if cam.data.type != 'PERSP':
        raise ValueError('Expected a perspective camera')
    frame = cam.data.view_frame(scene=scene)
    a, b, c, d = frame
    u = uv[0] / scene.render.resolution_x
    v = uv[1] / scene.render.resolution_y
    direction = cam.matrix_world.to_quaternion() @ d.lerp(a, u).lerp(c.lerp(b, u), v)
    eye = cam.matrix_world.translation
    n = Vector(normal).normalized()
    dot = n.dot(direction)
    if abs(dot) < 1e-7:
        raise ValueError('Ray parallel to plane')
    k = n.dot(Vector(origin) - eye) / dot
    if k <= 0:
        raise ValueError('Intersection behind camera')
    return eye + k * direction


def mesh(group, name, center, vertices, faces, material, bevel=0.):
    """Supply local points and outward winding. Origin is the intended pivot."""
    data = bpy.data.meshes.new(name)
    data.from_pydata(vertices, [], faces)
    if data.validate():
        raise ValueError(f'Invalid geometry in {name}')
    data.update()
    data.materials.append(material)
    obj = _link(group, name, data, center)
    if bevel > 0:
        edge = obj.modifiers.new('Edge highlights', 'BEVEL')
        edge.width, edge.segments, edge.harden_normals = bevel, 3, True
        obj.modifiers.new('Flat faces', 'WEIGHTED_NORMAL').keep_sharp = True
    return obj


def box(group, name, center, size, material, bevel=.004):
    if min(size) <= 0 or bevel < 0 or bevel * 2 >= min(size):
        raise ValueError(f'Check dimensions and edge radius for {name}')
    a, b, c = (v / 2 for v in size)
    verts = [(-a,-b,-c), (a,-b,-c), (a,b,-c), (-a,b,-c),
             (-a,-b,c), (a,-b,c), (a,b,c), (-a,b,c)]
    # Face indices in this order: -Y, +X, +Y, -X, top, bottom.
    faces = [(0,1,5,4), (1,2,6,5), (2,3,7,6), (3,0,4,7), (4,5,6,7), (3,2,1,0)]
    return mesh(group, name, center, verts, faces, material, bevel)


def patch(obj, material, face_pixels, frame):
    """One list of top-left source coordinates per face, in polygon loop order."""
    w, h = frame
    data = obj.data
    if data.users > 1:
        raise ValueError('Make the mesh single-user before changing UVs')
    uv = data.uv_layers.active or data.uv_layers.new(name='Paint')
    uv.active_render = True
    for index, coords in face_pixels.items():
        face = data.polygons[index]
        if len(coords) != face.loop_total:
            raise ValueError(f'Wrong corner count on {obj.name} face {index}')
        if any(not (0 <= u <= w and 0 <= v <= h) for u, v in coords):
            raise ValueError('Split the face or use a clean interior texture patch')
    data.materials.append(material)
    for index, coords in face_pixels.items():
        face = data.polygons[index]
        face.material_index = len(data.materials) - 1
        for loop, (u, v) in zip(face.loop_indices, coords):
            uv.data[loop].uv = (u / w, 1 - v / h)


def project(scene, cam, obj, material, faces):
    """Use only on author-confirmed unoccluded faces. Split at depth changes."""
    bpy.context.view_layer.update()
    mapping = {}
    for index in faces:
        face = obj.data.polygons[index]
        center = obj.matrix_world @ face.center
        normal = obj.matrix_world.to_3x3().inverted().transposed() @ face.normal
        if normal.dot(cam.matrix_world.translation - center) <= 0:
            raise ValueError(f'Back face {index}')
        points = [pixel(scene, cam, obj.matrix_world @ obj.data.vertices[i].co)
                  for i in face.vertices]
        if any(z <= cam.data.clip_start or z >= cam.data.clip_end for u, v, z in points):
            raise ValueError(f'Face {index} outside depth range')
        mapping[index] = [(round(u, 3), round(v, 3)) for u, v, z in points]
    patch(obj, material, mapping, (scene.render.resolution_x, scene.render.resolution_y))


def mechanism(group, name, pivot, parts, axis='Z', amount=math.pi / 2, slide=False):
    """Bind unparented parts to a pivot. Positive rotation follows the right-hand rule."""
    bpy.context.view_layer.update()
    if not parts or any(o.parent for o in parts):
        raise ValueError('Pass unparented assembly roots')
    ctrl = _link(group, name, None, pivot)
    ctrl.empty_display_size = .1
    ctrl['open'] = 0.0
    ctrl.id_properties_ui('open').update(min=0., max=1.)
    bpy.context.view_layer.update()
    for obj in parts:
        obj.parent = ctrl
        obj.matrix_parent_inverse = ctrl.matrix_world.inverted()
    index = 'XYZ'.index(axis)
    prop = 'location' if slide else 'rotation_euler'
    base = ctrl.location[index] if slide else 0.
    driver = ctrl.driver_add(prop, index).driver
    var = driver.variables.new()
    var.name = 'fraction'
    var.type = 'SINGLE_PROP'
    var.targets[0].id = ctrl
    var.targets[0].data_path = '["open"]'
    driver.expression = f'{base!r} + {amount!r} * fraction'
    bpy.context.view_layer.update()
    return ctrl


def save(scene, path):
    dest = Path(path).resolve()
    if dest.exists() or dest.suffix != '.blend':
        raise ValueError('Choose a new .blend destination')
    if bpy.context.scene != scene or not scene.camera:
        raise ValueError('Activate the target scene and its camera')
    bpy.context.view_layer.update()
    bpy.ops.wm.save_as_mainfile(filepath=str(dest), compress=True)


def revolve(group, name, origin, axis, profile, material, segments=48, closed=False):
    """Revolve (axial offset, positive radius) pairs. Use a closed profile for rings."""
    if segments < 3 or len(profile) < (3 if closed else 2) or not Vector(axis).length:
        raise ValueError('Invalid revolution axis or sampling')
    if min(r for _, r in profile) <= 0 or profile[0] == profile[-1]:
        raise ValueError('Use positive radii and omit the repeated seam point')
    a = Vector(axis).normalized()
    u = a.orthogonal().normalized()
    v = a.cross(u)
    circle = [u * math.cos(math.tau * i / segments) + v * math.sin(math.tau * i / segments)
              for i in range(segments)]
    verts = [a * offset + radius * d for offset, radius in profile for d in circle]
    faces = []
    for j in range(len(profile) if closed else len(profile) - 1):
        start = j * segments
        end = (j + 1) % len(profile) * segments
        for i in range(segments):
            k = (i + 1) % segments
            faces.append((start+i, start+k, end+k, end+i))
    curved = len(faces)
    if not closed:
        faces.extend([list(reversed(range(segments))), list(range(len(verts)-segments, len(verts)))])
    obj = mesh(group, name, origin, verts, faces, material)
    for face in obj.data.polygons:
        face.use_smooth = face.index < curved
    return obj


def grid(group, name, origin, sample, material, columns, rows, thickness=0.):
    """Create a UV grid from a local (u,v) -> (x,y,z) surface evaluator."""
    if columns < 1 or rows < 1 or thickness < 0:
        raise ValueError('Invalid surface resolution or thickness')
    stride = columns + 1
    coords = [(i / columns, j / rows) for j in range(rows + 1) for i in range(stride)]
    verts = [sample(u, v) for u, v in coords]
    faces = [(k, k+1, k+stride+1, k+stride)
             for j in range(rows) for k in range(j*stride, j*stride+columns)]
    obj = mesh(group, name, origin, verts, faces, material)
    uv = obj.data.uv_layers.new(name='Surface')
    for loop in obj.data.loops:
        uv.data[loop.index].uv = coords[loop.vertex_index]
    for face in obj.data.polygons:
        face.use_smooth = True
    if thickness:
        obj.modifiers.new('Thickness', 'SOLIDIFY').thickness = thickness
    return obj
