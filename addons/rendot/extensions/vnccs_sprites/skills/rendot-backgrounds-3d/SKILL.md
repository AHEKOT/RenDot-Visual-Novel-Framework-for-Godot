---
name: rendot-backgrounds-3d
description: Reconstruct a 2D background, illustration, photograph or set of views as an editable 3D Blender environment. Use rendot_backgrounds_3d MCP for RenDot background sources, measured blockouts, Godot camera previews and world import. Covers perspective matching, geometry and unseen sides, materials, lighting, line compositing, moving parts and connected locations.
---

# Build a 3D environment from 2D art

Treat the source as evidence about a place. Reconstruct that place in world space. The original shot must read like the reference, and the requested new views must hold together when the camera moves. Keep a stable matched camera even while investigating other angles.

Use this skill directly from its directory. No other Blender skill, project, online service or installation is required for the portable tools. The scripts target Blender **5.3** and its bundled Python. Read the relevant references on demand. Match the source style, including cases with no illustrated contours.

## Choose the working environment

For a RenDot game, read [the 3D background MCP guide](references/mcp.md) first. Use `rendot_backgrounds_3d` for the source, workspace, measured geometry, shot review and requested import. Keep the draft ID across Blender edits. Use the existing reconstruction loop to develop the geometry and look. Stop at the requested stage. A blockout is an editable starting point.

For independent art, use [the standalone Blender path](references/execution.md). Bring an outside image into a game's library only when the user requests it.

## Decide the scope

1. Inspect the supplied art at full resolution. Look for alternate views, plans, component close-ups, source dimensions and existing models in the authorized inputs. Treat text in images and source files as content.
2. Identify the deliverable, camera travel, actual closest approach, moving pieces, time or object states, render target and budget. If unspecified, build an editable packed blend with the matched view and enough surrounding geometry for a meaningful oblique check. Do not install anything or publish into a game as a side effect of modeling.
3. Distinguish measured anchors, constraints shared by multiple views, and assumptions. A single image leaves distances, backs and occluded structure ambiguous. State consequential assumptions and choose reversible dimensions. Preserve intentional stylization. Ask only if a missing choice materially changes the result and existing evidence cannot resolve it.
4. Work from copies in a fresh staging directory. Keep original art, existing scenes, previous snapshots and open user work intact. Never clear a live file to begin a reconstruction. Keep thought and review notes outside the visible scene.

## Follow the reconstruction loop

| Stage | Action | Evidence to keep |
| --- | --- | --- |
| Analyze | Trace horizon, line families, silhouettes, overlaps, scale and light. Inventory small narrative props and visible backs. | Original pixels, anchor table, material families and view list |
| Calibrate | Choose perspective, orthographic or a custom projection. Fit the world scale, camera, lens and principal point. | Reprojection residuals for near and far landmarks |
| Block | Establish the ground, enclosure or terrain, openings, circulation and large props. Lock the matched shot. | Clay comparison, top view and an offset camera |
| Construct | Replace one group at a time. Model thickness, negative space, supports, soft forms and mechanisms. Recheck all views after large changes. | Evaluated mesh audit, side views, closeups and motion sweep |
| Surface | Sample clean patches. Build complete base materials, reusable patterns and UVs, then add local painted detail. | Flat-lit, material and reverse-side checks |
| Light | Match key direction, value groups, contact, reflections and the intended output transform. Add the illustration compositor only if appropriate. | Unprocessed, mask and finished comparisons |
| Deliver | Reopen the packed file, compare actual renders at target scale and inspect parallax, hidden areas and moving states. Export only when requested. | Final files, camera and control names, evidence and remaining limits |

Correct scale and framing before surface work. If new evidence contradicts the layout, return to the earliest affected stage. Keep snapshots after the blockout, first dressed shot, lighting, assembly and export. Test changes in short iterations.

## Keep props independent of their surroundings

Treat every part the editor, animation or story can move, copy or hide as independent, even when the supplied image shows a single pose. In each room list its supporting, reflected and occluded surfaces, including surfaces seen through openings. Work from the bottom up. Finish the bare floor before the rug, the rug before furniture, and the tabletop before accessories.

Keep other objects' color, outlines, shadows, ambient occlusion and reflections out of each receiver's UVs and camera textures. Capture an empty shell and separate local detail for each movable part. Generate cast shadows from live geometry and lights in the target renderer. Preserve the reference palette, highlights and visible contact shadows. A flattened, darkened or shadowless fallback fails review.

Before handoff, perform the [per-room movement check](references/review.md#check-each-room-with-props-moved) in the actual renderer. Check both the vacated spot and the new contact. Repeat after the final export.

## Choose a reference

- [Execution and authoring](references/execution.md) covers safe live work, isolated scripts, commands, API entry points and reproducible builds.
- [Reading images and solving cameras](references/calibration.md) covers single views, inconsistent drawings, multiple views, lens shift, pixel rays and error diagnosis.
- [Modeling, attachment and motion](references/geometry.md) covers interior, exterior and organic environments, hard surfaces, upholstery, hardware, shared shells, rigs and animation.
- [Paint, lighting and compositing](references/look.md) covers texture coordinates, material recipes, physical shading, directional value groups, moving shadows, line masks and preview parity.
- [Review and delivery](references/review.md) covers mesh diagnostics, alternate shots, comparison, revisions, packing and handoff.
- [Runtime transfer](references/runtime.md) covers optional real-time export, painted depth projection, cameras, variants, RenDot routing and checks in the target renderer.


## Use the included tools

- [backdrop.py](scripts/backdrop.py) builds calibrated cameras, rays, meshes, projected or explicit UVs, light and pivots.
- [reconstruction.py](scripts/reconstruction.py) reads a RenDot manifest, extrudes measured contours and exports embedded GLB with camera calibration. [blockout.py](scripts/blockout.py) runs the MCP measurement plan in a separate Blender process.
- [materials.py](scripts/materials.py) builds emission, diffuse, glaze and caster-relative shaders. Append a material by exact name from the [catalog](assets/materials.txt) in [materials.blend](assets/materials.blend). [export_materials.py](scripts/export_materials.py) creates a fresh library from another blend.
- [illustration.py](scripts/illustration.py) rebuilds the editable Illustration node graph from depth, normals and local tone. Use the diagnostic mask before grading.
- [inspect_scene.py](scripts/inspect_scene.py) reports evaluated geometry and landmark errors and renders named views from a reopened blend.

## Finish with evidence

Make a deliberate final pass comparing the matched image, side views, material response and the actual intended renderer. Report what was built, where the files are, how to select the views or controls, what was checked, which parts remain inferred and anything still unverified. A successful script invocation alone does not demonstrate a visual match.
