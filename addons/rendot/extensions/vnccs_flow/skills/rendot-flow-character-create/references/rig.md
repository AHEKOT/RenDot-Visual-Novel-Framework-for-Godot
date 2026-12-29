# Face, joints and volume

## Choose the scope of the edit

When transferring poses and emotions, work with the parameters and replacement art available in the current costume. On the same model compare the neutral face, the closest slider expression and the target expression. If only one feature differs, preserve the other settings and draw that feature in the model's style. Check its outline at the same scale, gaze direction and lighting.

Inspect a defective layer on its own and in the assembly with identical settings. A color or stroke mismatch on the layer calls for an art correction. A defect that appears only in the composite suggests draw order, masks or binding. For motion defects compare neighboring parameter values.

The mesh, UV and keyform techniques below apply when building or repairing the rig itself. Work within the task and tool capabilities. When updating presets use these techniques to diagnose defects and understand the limits of the controls.

## Eyes

- Clarify which side the task calls left. If the chosen reference is the eye on the left of the image, use that eye. On a front view this is the character's `R` side. Check coordinates. Preserve distinctive asymmetry unless the user requests symmetry.
- For alignment compare inner and outer corners, upper and lower arcs, visible sclera height, iris diameter and highlight position. Derive both neutral shapes from one local reference. When mirroring a mesh, reflect positions and corresponding UVs in their respective coordinate systems, reverse triangle winding and mirror keyforms. Preserve separate masks, layer order, lid controls and light direction.
- Test horizontal gaze. When mirroring an iris, correct the sign of its local X parameter once if needed to prevent divergence. Both pupils must track the same target. Clip the iris and highlight to the changing lid opening. Check half-closed eyes and the point where lashes meet.
- If one eye stretches when looking up, keep the head level and vary only `ParamEyeBallY`. Then center the gaze and vary `ParamAngleY`. Repeat with a sideways turn and tilt. This separates masking, iris trajectory and socket deformation issues.
- If head elevation is responsible, keep each socket center on its original path. Around it, give the sclera, iris and lids a smooth local surface with subtle perspective. Align lashes and brows. Isolate the surface from nose and cheek relief. Preserve successful side and downward keys. Eyes of equal size in front view can show natural foreshortening during a turn.

## Lips and skin tone

Hide the line, lip accents and residual tint layer one at a time. If a rectangle disappears, locate the foreign skin patch and remove the assembly's dependency on it. Maintain continuous face texture beneath the mouth. Inspect transparent margins over light and dark backgrounds.

Redraw the closed lip line with fine ends in the character's color and line weight. Use a separate `lip_closed` layer. Keep highlights and shadows separate with soft alpha. Bind them to `ParamMouthOpenY` and `ParamMouthForm` curves. Account for a shifted UV origin after importing cropped alpha bounds. Check closed lips, a small opening, speech, extreme expressions and transitions. Look for double outlines, jumping corners, empty strips and rectangular changes of skin tone.

## Arm and hand anatomy and length

1. Use the approved neutral model as the reference. At matching scale trace both arms from the shoulder joint centers through elbows and wrists to fingertips. Use the character's left and right.
2. Measure shoulder to elbow and elbow to wrist separately. Compare both segments and their sum. Measure each hand from the wrist through the middle finger base to its tip. For each digit compare individual phalanx lengths and their sum with the corresponding digit on the opposite hand and reference model. Follow the joints around bends.
3. Enlarge both hands. Check wrist attachment, thumb side, finger count and order, joints and natural bends. Trace each finger to its tip or point of occlusion. Check for fused or forked fingers and penetration of the palm or a held object.
4. For occlusion or foreshortening, inspect a separate layer, mesh or additional view with clear landmarks. Compare with the assembled figure. When swapping arm models inspect frames before, during and after the swap. Verify consistent proportions and lengths, allowing for apparent shortening due to pose and camera angle.

## Shoulder and sleeve

1. Compare joint centers and shoulder silhouettes in neutral. Show torso and sleeve separately. Identify which layer draws the outside edge and which carries the cloth fold. The seam needs a continuous line without a step.
2. For parts on one canvas, split at a shared UV boundary with coincident vertices. Link seam points with `glue` where supported or match keyforms. For separate drawings add hidden overlap and tuck the edge along the tangent. Check texture and shadow continuity.
3. Blend the torso into the sleeve cap. As the arm lifts, round the cap, gather fabric at the underarm and preserve elbow and hand motion. Keep the free sleeve and the gap at the waist clear of glue.
4. If breathing or leaning separates the seam, compare one landmark through both deformer chains in common coordinates. For example, compute the `Breath` mesh after `BodyTurn`, then locate the seam within it. Compare against the shoulder's `Carry` branch. Correct the residual locally at the sleeve cap while retaining elbow and wrist axes.

## Three-quarter turns of the torso and legs

Isolate torso rotation with head, arms and secondary physics held constant across frames. Track relative motion of the central fastener, side seams, fabric tears, knees and soles. Uniform compression in one plane makes the figure look flat.

- Give the rib cage and pelvis their own depth. Expose the near side and foreshorten the far side. The center fastener travels farther across the curved surface than a side seam. Keep the collar attached to the neck.
- Below the pelvis gradually separate the axes through each hip, knee and ankle. Estimate radii from the silhouette at each height. For a section centered at `c` with local depth `z`, start with `x' = c' + (x − c) cos θ + z sin θ`. Vary depth smoothly from front to edges. Include motion of the axis itself. Tune overlap and perspective to the artwork.
- Skin, fabric and shadow inside a tear follow the same leg. Preserve knee thickness and the volume of folds. For a planted stance, taper rotation toward the feet and keep soles grounded.
- If the result still looks flat, inspect exported vertex coordinates. Compare the displacement of a front detail and an edge at equal height. Check mesh density along the **entire** deformer chain. On Alina, a sparse child breathing mesh averaged two independently computed legs. Refine only the necessary meshes, preserving neutral nodes and interpolating all linked keys. Check viewer memory and speed.

To diagnose folds, compare the sign of each triangle's oriented area against its neutral frame. Distinguish intentionally hidden or degenerate triangles from visible cloth inversion. Inspect combined body and clothing alpha for gaps. Distinguish background between limbs from holes inside the silhouette.
