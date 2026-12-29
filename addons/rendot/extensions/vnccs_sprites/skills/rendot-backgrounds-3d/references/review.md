# Review and handoff

## Inspect a reopened copy

Use the shell variables from [execution](execution.md). Supply a fresh output directory. Camera names come from the blend. Omit the render arguments to get an inventory first.

```sh
"$BLENDER" --background --factory-startup --disable-autoexec --python-exit-code 1 \
  "$WORK/new.blend" --python "$S/scripts/inspect_scene.py" -- \
  "$WORK/check-02" --anchors "$WORK/anchors.json" --render Match --render Side \
  --frame 12 --percent 25 --samples 8
```

The optional anchor file contains measured world points and expected top-left pixels at **full** frame size. Use matching image dimensions. This example uses a centered level perspective in a 1600 × 900 frame.

```json
[
  {"camera":"Match","world":[0,5,1.5],"pixel":[800,450],"label":"center"}
]
```

Read `scene.json` for camera names, external images, linked libraries, invalid object drivers, evaluated topology in the current view layer, bounds, triangle counts and per-anchor errors. Renders are numbered in requested order and use CPU Cycles. The percentages affect render size only. The report describes the evaluated viewport at a single frame. Also check render-only modifiers, excluded collections, instances, non-mesh surfaces, shader dependencies, external caches and animation in the target context.

## Diagnose before revising

1. Compare a clay view and silhouette overlay at identical crop to the input. Measure landmarks at multiple depths, including held-out corners. Blink the images. Compare grayscale value masses separately from color and fine marks.
2. Review solid, wire and reflective views from the sides, rear, above, nearest approach and inside every usable opening. Look for non-planar flats, pinched highlights, negative scale, reversed normals, poles in curved highlights, clipping and duplicated coincident surfaces. Check duplicates by position tolerance and self-intersection using a BVH. Handle intentional open boundaries explicitly. A closed surface can still be entirely inside out.
3. Use a UV checker to find stretch, mirrored writing, incorrect texel density, islands too close for the bake margin and invalid overlaps. Toggle local projection, baked light, each caster group and outlines independently. Inspect at full resolution and with target filtering.
4. Validate rest, intermediate, extreme and return poses. Track minimum clearance and watched pivots. Verify dependent reflections, moving contacts, shadows and visibility. Look for spline overshoot between keys.
5. Test a lateral move and a dolly, including the widest and closest required camera. Check parallax, disocclusion, normal flips, false projected edges, missing backs, near-plane cuts, LOD transitions and shimmer. Recheck after every topology or camera change.
6. Change one cause at a time. Keep a last good snapshot and compare subsequent versions to the same shot before accepting them. If a local correction compromises other views, fix the shared geometry or separate the view-specific treatment.

## Check each room with props moved

Use a disposable instance in the intended renderer. Keep the camera, exposure, light settings, resolution and filtering fixed for each comparison. Record the room, view, prop, receiver and evidence for each affected state.

1. Capture the dressed shot. Compare brightness, palette, edge treatment, glints and shadow shapes with the approved reference. Include the real story variants and connected views through doorways.
2. Translate or rotate each editable group past its old footprint, hide it, then restore it. Check that its outline, reflected color and contact shadow leave the old location, that shading follows the new position, that hiding removes the contribution, and that reset reproduces the original. Inspect thin objects, all furniture legs, hardware, drapery, bedding, rugs, wall fixtures and visible lamp housings. Remove stacked items one layer at a time.
3. Repeat close up and obliquely. Inspect seams, grain and grout across exposed areas. Check the base UVs and each projection separately. A trace present in both points to shared material inputs or a contaminated bake. A projection-only trace calls for new isolated color and ownership passes. For a live-shadow check, briefly toggle the caster or light's shadows while holding geometry still. Confirm a visible difference at the contact, then restore the final lighting.
4. Reject residual silhouettes, doubled edges, baked reflections, floating props, missing shadows and changes to unrelated surfaces. Repair the responsible source layer and repeat the affected shots with all final effects enabled. Report any angle or state that could not be inspected.

## Deliver

Pack allowed image resources, resolve linked dependencies and reopen the result independently of the source directory. Confirm the intended camera, active view layer, frame, aspect, world, lights, color transform, compositor and controls. Preserve the editable master separately from any flattened or triangulated exports. Include the requested outputs, a concise description of how to select views or move parts, relevant assumptions and unverified limitations. Keep internal diagnostics outside the delivered scene.
