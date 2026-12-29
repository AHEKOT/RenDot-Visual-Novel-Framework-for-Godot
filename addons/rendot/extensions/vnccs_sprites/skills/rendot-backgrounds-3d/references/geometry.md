# Build editable geometry and motion

## Block the whole place

Set the ground and a credible scale. Lay out near, middle and far masses in plan, including off-camera space needed for alternate views. Check silhouette, negative space, headroom, opening widths, clear passage and floor contacts in a neutral clay pass. Move the camera sideways and behind the main foreground object. An unseen wall that clips the matched camera needs a deliberate cutaway, visibility rule or adjusted framing.

Organize by location, architectural layer and functional assembly. Give every movable object a stable root, a meaningful pivot, local axes and a rest pose. Use real dimensions and unit object scale before bevels, displacement, collision or caster-coordinate shading. Use linked mesh data for genuinely repeated parts and single-user data before per-instance UV edits. When replacing a draft section, remove only its own temporary objects. Check mesh users, shared materials, driver targets and shader object references first.

| Environment | Build first | Detail that survives a new angle |
| --- | --- | --- |
| Interior | Floor outline, wall thickness, ceiling, portals, window depth | Reveals, jambs, casings, skirting, returns, arch soffits, fixtures |
| Exterior | Ground slope, street width, roof and facade rhythm, setback | Curbs, stairs, drainage, balconies, recessed openings and roof undersides |
| Organic landscape | Horizon ridges, slope breaks, water level and paths | Silhouette rocks, layered branching, varied clusters, roots, shore contact |
| Industrial or fantasy | Structural modules, clearance envelope and mechanical supports | Panel breaks, channels, bearings, fasteners, protected cable runs |
| Distant vista | Scale and atmospheric layers against the widest move | True ridges and parallax layers at the distances that reveal separation |

For terrain, triangulate major ridge and valley lines before adding detail. Preserve drainage and stable walking surfaces. Scatter by slope, exposure and species in deterministic clusters, with exclusion zones around paths. Use cards only for details whose angular range and silhouettes support them. For water, build the bed, near bank and reflected surroundings, separate transparency from reflection and inspect shoreline intersections at low angles.

## Choose construction by shape

- **Flat panels and openings.** Cut a real aperture by building wall segments around it or by clean through-cutters. Extend cutters beyond both sides. Resolve near-coplanar slivers. Add reveals and backing. A painted rectangle will fail as soon as a door opens.
- **Manufactured props.** Block the primary silhouette, place cuts and seams, then add rounded edge highlights, inset trim and fasteners. Prefer Boolean → bevel → weighted normals for planar products. Keep large rolled forms separate from tiny highlight radii. Fit the bevel below half the thinnest local span. Start with two or three segments for a small highlight and review at delivery scale. Flatten distorted flats before tuning normals. Check tangency with a grazing reflection and a wire view.
- **Smooth products.** Use a subdivision cage with purposeful loops around silhouette changes, even spacing through curves and poles away from highlights. Keep flat panels planar. Do not stack correction modifiers over broken topology.
- **Turned and swept pieces.** Revolve a radius/height profile for cups, handles, legs and taps. Include the lip, inside wall, base ring and thickness. Join rings with consistent winding. Use aligned path frames for cables, handles and trim. Avoid duplicate seam vertices and close exposed ends. Use the profile helpers in [backdrop.py](../scripts/backdrop.py).
- **Soft construction.** Build the mattress, fitted sheet, cushions and draped fabric independently. Model load, compression, contact, gravity, hanging corners and a continuous hem. Use parameterized grids with broad sag, localized fold functions and edge roll, then subdivision and thickness. Align seams and UV direction with the cloth. Check penetrations from below and along the bed. Use the parametric grid helper in [backdrop.py](../scripts/backdrop.py).
- **Small props.** Match negative spaces inside handles, the tilt of a frame, page thickness and cast contact. Attach supporting hardware to its parent. A recognizable foreground detail needs sufficient geometry for the closest shot. Background microdetail can live in paint or normals.

## Reuse rooms without baking in errors

For a mirror, reflect in a defined plane, bake the reflection into local mesh coordinates, reverse winding once if required and recalculate normals. Rebuild tangent space, inspect UV orientation, lettering, handle handedness, parents, drivers and light directions. Retain separately named cameras. Reuse the compatible construction and replace room-specific furnishings, palette, pictures and missing-object variants.

For connected rooms, define a portal by center, normal, width, height, sill and wall thickness. Map a room's portal frame onto the receiving frame with opposed normals and a common up direction. Solve rotation and translation before adjusting geometry. Relocate whole modules or trim a run at a seam. Scaling a finished space indiscriminately also changes tile size, circular fittings and hinge clearances. Keep a single shared wall opening, frame, moving leaf and control. Inspect ceiling and floor continuity, shadows and views through the open doorway.

## Mechanisms and animation

Set the actual hinge axis or slide rail before detailing. Separate static jamb, moving leaf, attached hardware, latches and independent bolts. Parent with preserved world transforms. Expose normalized opening 0–1 with a documented rest state. An animated control should drive every dependent part, including linked shadows and indicators. For a multistage airlock release the latch, then retract the leaf and settle the mechanism. Use a clamped smoothstep per interval, `q²(3−2q)` for `q=clamp((p−start)/(end−start),0,1)`.

```python
ctrl = bg.mechanism(group, 'Slide', (0, 0, 0), [panel], axis='X', amount=1.4, slide=True)
for frame, value in [(1, 0.), (12, 0.), (52, 1.), (70, 1.)]:
    ctrl['open'] = value
    ctrl.keyframe_insert(data_path='["open"]', frame=frame)
```

Block extremes, contact and holds first. Check timing with stepped playback, refine interpolation and prevent overshoot. Preserve brief mechanical accents when appropriate. Sample the sweep in both directions, including intermediate poses near jambs. Test evaluated vertices in world space with bounding boxes and a BVH on candidate pairs. Inspect containment and minimum gap separately. Triangle intersection alone misses a fully enclosed object. Exclude only intended mating contacts. Confirm that cameras can pass through the opening and no attached detail stays behind.
