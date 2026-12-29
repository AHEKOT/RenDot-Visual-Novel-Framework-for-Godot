# Reproduce the visual language

## Establish the target

Decide which image has authority. A painted original, a saved Material Preview viewport, a final Cycles render and a game capture can all differ. Record renderer, view transform, exposure, gamma, world, camera, resolution, antialiasing and post effects. Compare the same output channel throughout. Use Standard with neutral exposure as a starting point for display-referred illustration. For photographic lighting, choose a suitable filmic transform early and keep it fixed. Compare a neutral card and several known swatches through the entire path.

Separate the image into value groups, key direction, highlights, contour treatment, atmospheric layers, local color and unique marks. Sample representative midtones away from outlines and shadows. Determine which shadows are part of the art direction and which must respond to movement. Changing the camera should reveal clean material under removable props.

## Allocate textures

1. Give every face, including unseen sides, a credible base. Use complete procedural materials or a non-overlapping atlas. Set scale by a repeated physical feature. Align grain, seams and brush direction with the construction. Break repetition using a small number of controlled variations.
2. Keep a named source UV layer for painted strokes, and a separate bake UV layer with padding. Preserve explicitly referenced layers on evaluated meshes. Keep source painting in sRGB, and use Non-Color for masks, roughness, metalness, normal, height and depth. Convert sRGB samples to scene linear before node math. The included `rgb` helper accepts six hexadecimal digits.
3. Use clean patches from the actual material. Exclude foreground silhouettes, cast shadows that should move, reflections, edge ink, labels and hardware. Reconstruct missing areas from adjacent uninterrupted paint, deliberate strokes or procedural variation. Mirror grain only where the join makes sense. Use `patch` for hand-selected corners and `project` only on verified visible geometry. It rejects back faces and out-of-range vertices, but cannot identify painted occluders.
4. For hand-drawn details, create a transparent, oversampled plate of filled curves or tapered strokes in local UV space. Use a deterministic seed for irregular grain. Render it separately with a neutral transform, pack it, then blend by a mask over the base. Keep fabric folds in material coordinates so the stroke follows the surface. Check for UV stretch, color fringes and bleeding at mip levels.
5. Resolve view conflicts using confidence, incidence and visibility. Split seams along real edges. Never stamp the same detail on the front and the occluded surface behind it. Inspect a moving camera with the projection turned off to expose holes.

## Build the shader

[materials.py](../scripts/materials.py) combines an emission and a diffuse response driven by the same color, then adds an optional glossy lobe. The defaults retain most of the painted palette. `shadow` is the factor toward diffuse. Use about 0.17 on already painted surfaces and increase it where form needs more dynamic shading. `gloss` is a mixing weight. A narrow colored glaze can be effective around 0.05–0.10. Tune against the source. In Cycles the helper disables direct emission sampling for the illustrative material.

```python
base = bg.painted('Local pigment', '9b879c', shadow=.32, gloss=.045)
detail = bg.painted('Illustration UV', '9b879c', image=image, shadow=.17)
metal = bg.append_material('Brushed steel')
```

For a graphic surface independent of the image, use a normalized light vector L and a unit normal N in the same space. Compute `t=0.5+0.5*dot(N,L)`. A four-color ramp can hold shadow until 0.38, transition to the midtone at 0.46, hold until 0.59, reach the light color by 0.746 and add a highlight near 0.928. Soften the thresholds for painterly art. Use world normals for common illumination and object normals for intentional local design bands. Keep the coordinates consistent when modules rotate.

| Finish | Useful construction |
| --- | --- |
| Wood | Stretch object coordinates along the grain. Use low-frequency warp and fine noise across it. Ramp through related warm colors. Orient end grain separately. |
| Painted metal | Delineate large value planes, an edge roll and sparse glints. Use a dielectric coat above a metallic substrate where paint has chipped. |
| Porcelain | Round rims and vary warm light, muted midtone and cool occlusion. Use a restrained narrow glaze. Keep the cavity darker. |
| Cloth | Use broad value shapes, local folds, matte roughness and soft grazing sheen. Introduce weave only where the camera resolves it. |
| Glass | Add real thickness, consistent normals and reflections. For a graphic style, local tint and a selective reflection mask can preserve legibility. |
| Plaster or stone | Layer broad stains and subtle tooth in object or shared world coordinates. Place wear near plausible contacts. Separate structural joints from surface noise. |

For physical rendering use a Principled BSDF with measured albedo, roughness, metallic or dielectric behavior and correct normal convention. Keep direct light out of the albedo. Feed tangent-space normals through a Normal Map node with the matching UV. Use real displacement where relief changes the silhouette. Inspect under a neutral broad source and a grazing strip before assigning a material across the environment. The [shader catalog](../assets/materials.txt) is a starting palette.

## Light and contact

Read key direction from cast shadows and plane brightness. A vertical pole of height h with a level-ground shadow of length l implies an elevation near `atan(h/l)`. Direct rays point toward the shadow tip. Match the penumbra using emitter size or sun angle. Pick a sky or bounce color from the large shadow masses. Inspect grayscale before adding accents. Use area lights for openings and luminous panels, a sun for parallel light, and negative fill where the source holds deeper values. Check that specular reflections have an environment to reflect. Avoid duplicating light already painted into a texture.

For movable parts, use real shadow casters and receivers. Match the reference's lit colors first, then adjust light direction, softness, shadow bias and strength against the reference. Check small contact gaps, grazing walls and self-shadow stripes. Keep a deliberate painted surface response independent of visibility. Check reflection probes, ambient occlusion and the compositor for traces of removed geometry.

The optional `shade` helper is a still-preview effect. It builds a receiver shader using the caster’s object coordinates. The coordinates remain valid after the object is hidden. A capture would flatten the mask onto the receiver. Keep this effect out of delivered dynamic shadows.

```python
bg.shade([receiver_material], 'Contact', '352947', [
    (caster, (0., 0., 0.), .32, .18, .025, .018, .47, 'xy'),
    (second_caster, (.01, .03, 0.), .08, .05, 'ellipse', .009, .38, 'xy'),
])
```

Each entry specifies the object, local center, two positive half-extents, corner radius or `'ellipse'`, positive feather distance, opacity and axes. The `xy` mask projects vertically. The `xz` treatment includes a depth band for wall contact.

For an existing preview, wrap the actual synchronous UV bake and each camera capture in `with bg.without_contacts(materials):` on the staging copy. This bypasses the helper's `Cast shadow` mixers and restores them afterwards. The GLB bridge uses the same guard. Isolate the geometry and disable cross-object AO, shadow rays and reflected contributions separately. Inspect other node groups, decals and painted image inputs manually. The guard cannot remove effects already stored as pixels.

## Rebuild the Illustration compositor

Use [illustration.py](../scripts/illustration.py) on a staged scene. It replaces the effect named `Illustration`, enables depth and normals on the first view layer, selects CPU compositing, disables Freestyle and adjusts sampling. Check the other effects and the active layer. Use `bg.ink(scene, debug=True)` to view the mask. Rebuild with `bg.ink(scene, density=.83, color='201627', distance=30.)` for the finished result. The distance is a starting depth cap in scene units. Set it beyond the important surfaces.

| Branch | Construction and initial thresholds |
| --- | --- |
| Outline | Clamp Z. Divide the absolute difference between softened and original Z by Z. Remap 0.008–0.018 for silhouettes and 0.00165–0.009 for small relief. |
| Crease | Encode normals into 0–1. Measure distance from softened normals. Remap 0.041–0.165 with weight 0.58. Gate fine relief with variation 0.006–0.042. |
| Edge | Combine by maximum, antialias with 0.055 and soften with strength 0.16. |
| Interior | Take the square root of luminous value. Subtract it from softened value. Remap 0.022–0.117 and scale by 0.47. Combine with contours. |
| Exclusion | If a value AOV called `Ceramic` is available, use white for surfaces that need suppressed line weight. Multiply the mask by `1−0.985*AOV`. Create and write the AOV before constructing the graph. |
| Grade | Apply Diamond Sharpen at 0.08. Mix toward a three-pixel blur at −0.19 for local contrast. Blend the ink color by the weighted mask. |

Inspect silhouettes, coplanar joins, tiny trim, grout, vegetation, highlights, sky and diagonals. Raise thresholds where fine lines chatter, use local exclusions for repeated marks and reduce density where texture already carries ink. Check the final pixel size and several adjacent frames. A second outline pass can double the weight. Leave the graph off for styles that do not use it.

If Material Preview is the target, use `bg.enable_preview()` in the intended workspace, select the correct camera, enable scene world and lights, set the compositor to Always, hide overlays and reset viewport offsets. Verify the actual viewport against the output file. Headless Cycles is a separate review channel.
