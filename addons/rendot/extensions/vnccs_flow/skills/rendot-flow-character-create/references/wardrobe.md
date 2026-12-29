# Clothing fit

## Add a part to an existing costume

In Flow, inspect the full costume and then the layers that will touch the new part. Sample the material in light, midtone and shadow. For exposed skin use neighboring areas of the same model. Use the scene drawing to locate joints, the hand and the direction of folds around bends.

For a hand at the temple, give the drawing tool the model in the intended costume and its current sleeve. Describe the shoulder, elbow, cuff, palm and fingers. Request the whole sleeved arm, including extra fabric beneath the shoulder and the wrist under the cuff. Preserve the model's material, highlights, shadows, detail scale, outline thickness and wear.

Assemble one variant. First view the full figure at game scale. Then compare sleeve to front panel, hand to face and seam to adjacent lines. Brightness differences should follow the shape of the fabric and light direction. Redraw if the material color, shading or technique changes under identical lighting. Tune the transition once both endpoints look coherent.

## Mannequin

Keep the original rig as a reference. In the derivative preserve canvas dimensions, coordinates, facial parameters and the positions of neck, joints, hands and feet. Compare matching poses. Align landmarks through mesh and UV transforms as needed.

Transfer the approved head, face and animation intact. If a technical clothing base is required, use a neutral continuous surface without intimate detail. Preserve visible clavicles, the notch at the base of the neck, chin shadows and the shapes of shoulders, knees, hands and feet. Remove traces of earlier clothing, including seams and cast shadows. Reuse an existing mannequin for costume changes.

## Prepare the outfit

1. Inventory the pieces and compare with the design reference. Record length, ease, fasteners, neckline, cuffs, texture and the pattern of stains, scuffs and tears. Keep intentional dirt and wear when restoring sharpness.
2. Prepare artwork at sufficient resolution for the tightest close-up. Specify the target geometry and the clothing design separately. Check fit at game scale.
3. Obtain separate transparent items with complete artwork in hidden areas. Layered outfits often need a shirt with its own sleeves, jacket back and front panels, sleeves, lining, hood, cords, trousers and shoes. Split each item according to motion and overlap.
4. Align landmarks from neckline to soles. Adjust width locally at each height. Avoid scaling a whole set to fix one edge. Split a continuous fabric drawing between meshes using shared UVs. Independent pieces should remain complete when the outer layer is removed.

Example request for a shirt partly covered by a jacket

> Draw one complete shirt in the exact A-pose and scale of the first reference, with the cut, stains and folds of the second. Keep the neckline, shoulders and hem on their marked landmarks. Complete both sides and both sleeves, including fabric under the jacket. Use a fully transparent background. Include only the shirt, excluding the body, hair, jacket and jacket shadow.

If the generator repeats a cutout from a neighboring item, first obtain a natural view without the occluder. Request the desired layer from that view. For another pass specify the defect boundaries, required extension and areas to keep unchanged.

## Independent motion

- The shirt breathes with the rib cage. Anchor the jacket at the shoulders while allowing its panels, hem and folds to move independently. Cords and fabric ends can trail the motion. A panel shadow moves with its panel and stays clipped to the underlying surface.
- Hide the jacket together with its shadows, cords and hood. Inspect the shirt for gaps or traces of fasteners. Then hold the torso and shirt still while opening the panels. Check both sides, underarms and waist.
- Trouser tears reveal the corresponding leg. Keep loose threads in front, shadow along the inner rim and continuous skin behind the opening. No background should show through the knee in motion. Check the separate leg axes in the [rig guide](rig.md).

## Hood and hair

**Silhouette.** Measure width relative to shoulders at several heights on the reference. Fit the crown, temples, face opening and lower folds separately. Alina's hood has a round top with room for thick hair and lower corners reaching the shoulders. When widening the crown, preserve the lower fit, brow line and collar location. Derive proportions separately for each character.

**Depth.** Place the back and far lining behind the hair. Compressed back strands lie between them and the near rim. The face and bangs show in the opening. The near rim covers roots where the fabric rests on the hair. Loose curls emerge in front over the lapels. Split a strand that crosses the rim at its exit point. Check local overlap because one global order may be wrong.

**Hair volume.** If loose hair exceeds the hood width, draw a gathered back hairstyle for this outfit. Match color, highlights and curl pattern. Fill the visible hood cavity at the neck. Use a lining mask to prevent penetration and leave front tips outside it. Let roots partially follow the fabric and progressively release the tips. Keep the original uncovered hairstyle separately.

**Folds.** The crown follows the head with room for volume. The front seam travels farther than the sides in a turn. Fix only the sewn area at the neckline. Outer lower corners should lift and slide along the shoulders during tilts. Gather fabric at shoulder contact and distribute compression broadly to avoid a sharp crease. Preserve the visible edge length with perspective foreshortening. Leave the rest of the hem free.

**Verification.** Play scene angles and transitions with physics on. For a new rig also test the limits on each axis and diagonal. Track the attachment point, outer corner, side length and hair strand. Temporarily hide hair in preview to inspect the join. Check for torn seams near cords, hair through cloth, facial readability and the lower fold lifting off the shoulder during a tilt.
