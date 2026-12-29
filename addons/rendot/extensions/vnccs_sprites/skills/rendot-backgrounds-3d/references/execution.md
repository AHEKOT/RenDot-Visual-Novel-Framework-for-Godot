# Run a reconstruction

## Choose an execution channel

Use the user's preferred channel. With an authorized live Blender bridge, inspect the version, active scene, mode, camera, selection, file path, dirty state, collections, linked data, render settings and viewports first. A bridge such as `execute_blender_code` executes in that session. Keep each operation small, bounded and repeatable. Use named collections, validate context before using operators and return a short summary. Re-fetch references after undo, removal or a file change. Never reset, purge or quit the user's session.

Use a separate Blender process for expensive builds, baking, audits, experiments and batch renders. Prefer the data API and BMesh. Release evaluated meshes and BMesh allocations. Only run reviewed local scripts. For a live preview, append a verified copy as a distinct scene or collection. Save a checkpoint first. Restore unrelated selection and viewport settings.

The tools target Blender 5.3 including `scene.compositor_effects` and shader nodes in compositor groups. Check `bpy.app.version` and RNA when porting. Earlier compositor, material, action and render-pass APIs differ. Check socket names and types in the running build. An external Python interpreter cannot supply the interactive Blender context.

## Prepare an isolated build

Set the skill directory as the current working directory. Use an absolute Blender executable if needed. Stage a copy of the user's image outside the project.

```sh
S="$PWD"
BLENDER=blender
WORK="$(mktemp -d)"
ART="/path/to/reference.png"
"$BLENDER" --version
```

## Author a new location

Keep an original Python recipe beside the staged references. Use an explicit scene per environment, functions per group and a short ordered builder. Save the recipe as `$WORK/build.py`. The following fragment establishes a camera, reconstructs one painted front from a measured rectangle and leaves a complete base on the other faces. Replace the pose, clean crop, depth and light direction.

```python
from pathlib import Path
import sys
import bpy

tools, output, art = sys.argv[sys.argv.index('--') + 1:]
sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(tools).resolve()))
import backdrop as bg

image = bg.reference(art)
w, h = image.size
scene = bg.new_scene('Reconstruction', w, h)
cam = bg.camera(scene, 'Match', (0, 0, 1.5), (0, 1, 1.5), .86*w)
group = bg.section(scene, 'Architecture')
a, b = (.30*w, .38*h), (.58*w, .62*h)
p, q = [bg.on_plane(scene, cam, uv, (0, 5, 0), (0, 1, 0)) for uv in (a, b)]
base = bg.painted('Plaster', 'b49c83', shadow=.45)
front = bg.painted('Clean facade', 'b49c83', image, shadow=.16)
block = bg.box(group, 'Facade', ((p.x+q.x)/2, 5.25, (p.z+q.z)/2),
               (q.x-p.x, .5, p.z-q.z), base, .006)
bg.project(scene, cam, block, front, [0])
bg.sunlight(scene, (.4, .2, -1))
bg.save(scene, output)
```

Run the recipe, then inspect the saved result from a second process. The command arguments after the double dash are consumed by the Python script.

```sh
"$BLENDER" --background --factory-startup --disable-autoexec --python-exit-code 1 \
  --python "$WORK/build.py" -- "$S/scripts" "$WORK/new.blend" "$ART"
"$BLENDER" --background --factory-startup --disable-autoexec --python-exit-code 1 \
  "$WORK/new.blend" --python "$S/scripts/inspect_scene.py" -- \
  "$WORK/review" --render Match --percent 25 --samples 8
```

Use `bg.patch` for an independently chosen clean crop. Coordinates follow polygon loop order. Face zero of `box` uses bottom left, bottom right, top right, top left looking along +Y. For a slanted surface use subdivisions or rectified UVs as described in [calibration](calibration.md). Use `bg.mesh` for custom local vertices and outward faces. Place its origin at the intended pivot. Reuse light and material instances. The scene helper preserves other scenes. Omit unrelated scenes in final handoff by building a clean copy.

## Reuse a material library

Read [the index](../assets/materials.txt) before appending. Use File → Append → materials.blend → Material or `bg.append_material('Oiled walnut')`. Reuse the returned datablock for repeated parts. Duplicate before a local edit. Check orientation, scale, lighting and the result on the real object. Numbered names are distinct stored datablocks.

```sh
"$BLENDER" --background --factory-startup --disable-autoexec --python-exit-code 1 \
  "$SOURCE_BLEND" --python "$S/scripts/export_materials.py" -- "$WORK/palette.blend"
```

The exporter writes a new blend and a same-stem catalog. It excludes image textures, explicit UV or attribute dependencies, object pointers, groups and animation. It reopens the library index to check material names and object/image dependencies. Keep dependent graphs with their actual targets or rebuild them using the [appearance recipes](look.md).
