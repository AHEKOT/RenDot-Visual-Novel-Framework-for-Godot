"""Run a measured blockout from a RenDot workspace in a fresh background Blender process."""
import json
from pathlib import Path
import sys

import bpy

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import backdrop as bg
import reconstruction as bridge


def build(manifest):
    folder = manifest.parent
    master = folder / "blockout.blend"
    if master.exists() or (folder / "candidate.glb").exists():
        raise FileExistsError("Prepare a fresh draft before rebuilding a blockout")
    plan = json.loads((folder / "blockout.json").read_text(encoding="utf-8"))
    if not bpy.app.background or bpy.data.filepath:
        raise RuntimeError("Use a fresh background process")
    previous = bpy.context.scene
    scene, cam, images = bridge.begin(
        manifest, eye=plan["eye"], target=plan["target"], focal_px=plan["focal_px"],
        principal=plan.get("principal"))
    bpy.data.scenes.remove(previous)
    group = bg.section(scene, "Blockout")
    paint = bridge.unlit("Source paint", image=images[0])
    bases = {}
    for part in plan["parts"]:
        color = part["color"]
        if color not in bases:
            bases[color] = bridge.unlit("Base " + color, color)
        bridge.solid(scene, cam, group, part["name"], part["outline"], part["origin"],
                     part["normal"], part["thickness"], bases[color],
                     paint if part.get("paint", False) else None)
    bpy.context.view_layer.update()
    if 'FINISHED' not in bpy.ops.wm.save_as_mainfile(filepath=str(master), check_existing=True):
        raise RuntimeError("Could not save the editable blockout")
    bridge.export(scene, manifest)


if __name__ == "__main__":
    path = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
    try:
        build(path)
    except Exception as exc:
        path.with_name("blockout-error.txt").write_text(str(exc), encoding="utf-8")
        raise
