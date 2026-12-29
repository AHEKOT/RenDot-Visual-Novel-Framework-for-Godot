---
name: rendot-flow-character-create
description: Create and update animated VNCCS Flow models in Godot through RenDot MCP. Use for Flow rigs, replaceable layers, costumes, motion, transitions and transferring gestures to an animated model. For mannequin poses intended for sprites, use rendot-sprites.
---

# VNCCS Flow characters in RenDot

For one or more mannequins intended for sprites, use `rendot-sprites` and `rendot_sprites_pose`. In this skill, scene sprites provide acting references for an animated Flow model.

Work in the Godot project where the user will see the result. Start an update from the registered character model and finish by checking the saved costume in motion. Use RenDot MCP to inspect the model, tune its parameters, add the required artwork, save changes and verify the result. Preserve the base and rig unless the user requested a replacement or repair.

## Decide what to transfer and what to preserve

1. Read the [RenDot MCP reference](references/rendot.md). Call `rendot_project_inspect`, then `rendot_flow_inspect` without arguments. For an existing character, repeat the call with the discovered `tag`. Check the game, costume, current `revision`, parameters, poses, emotions, motions, textures and bindings.
2. Read the episode from entry through the requested exit, including branches. Trace `show`, dialogue attributes, inherited costumes, repeated appearances and hiding. Inspect each distinct sprite and its line. Map them to the intended pose, emotion and transition. Check which other scenes, costumes and portraits share those names.
3. Use `rendot_flow_preview` to view the whole model and the relevant textures. Save the [original scene frame](references/rendot.md#scene-frame-and-script) before writing. Record which decisions the user delegated and which requirements for angles, expressions and methods apply across variants.

| Material | What it determines |
| --- | --- |
| Episode sprite and dialogue | Action, silhouette, support, both arm gestures, gaze and facial expression. Transfer these through descriptions and settings. Keep the original pixels in the source. |
| Active model in the selected costume | Facial features, proportions, joints, drawing style, skin and clothing colors, lighting, materials and line weight. Use it as the art reference for every new part. |
| Original game frame | Apparent size, placement, crop and grounding. Compare crown, eyes, shoulders and visible lower edge with the pose in mind. |
| Finished character layer or material supplied for assembly | The artwork for the part itself. Check compatibility with the target model before integrating it. |

For a new character use the approved artwork as the appearance reference. For a new costume follow the clothing design reference and retain the model's anatomy and face.

## Build one representative pose and expression

Pick a beat that exercises the hardest part of the task. For new arms, choose a gesture showing shoulders, hands and clothing overlaps. Make that frame cohesive and the transition to its neighbor smooth before extending the approach to other variants.

**Pose.** Check the model's existing body and arm positions. Compare the silhouette, contacts and placement of each elbow, wrist and finger. Prepare compatible replacement parts where the silhouette requires them. Convey movement through torso, arms and gaze within the model's natural head turn. Keep the user's constraints in force during idle motion and between keys.

**Expression.** Test existing sliders through `parameters` in `rendot_flow_preview`. Compare gaze, eyelid opening, brows, lips and visible teeth with the source expression. Save the matching values. If an important feature is out of reach, draw a variant of that specific facial part, bind it to the model and finish with the sliders. Check blinking and the return to neutral. Ensure no dialogue tag or alias triggers an expression the user excluded.

**New artwork.** Give the authorized drawing tool the active model and relevant parts. Describe the gesture or expression from the scene sprite. Request a complete part on transparency extending beneath neighboring layers. Check it in isolation and on the character. Keep working materials outside the game directory. See [fit and materials](references/wardrobe.md) and [face and joint checks](references/rig.md).

## Save through RenDot MCP

- For the current costume, call `rendot_flow_modify` with `tag`, `costume`, the current `revision` and only the requested changes. Write poses to `costume_poses` and expressions to `costume_emotions`. Keep pose, facial expression and motion independent. Use `sprites` for new art on the same mesh and `rig.layers` for a separately moving part.
- Use `rendot_flow_variation` for a costume derived from an existing one and `rendot_flow_create` for a new character. A top-level `source` in a modification replaces the whole rig. Supply it only for an authorized base replacement.
- Each write saves project resources. Take the next revision from the response. Reread the current state after a conflict or lost response. If an operation is missing, check connectivity and the current MCP capabilities. Explain any actual limitation and the change needed. Get the user's agreement before switching methods.

## Required arm and hand check

Check both arms against the [anatomical landmarks](references/rig.md#arm-and-hand-anatomy-and-length) on the first trial pose before continuing the series, in every subsequent pose and during transitions. Check hand anatomy. Compare arm, hand and corresponding finger lengths across sides, the reference model and the other poses, accounting for bending and perspective.

**Acceptance requires this check.** Correct discrepancies and check again. If you cannot verify a detail, identify the pose, side and reason. Report what you checked and which arm references you used.

## Inspect the result in the game

1. **Visual consistency.** View the assembled figure at game scale. Check that it reads as one drawing under consistent lighting. Enlarge the PNG from `rendot_flow_preview`. Compare the same materials across each seam for base tone, highlights, shadows, texture, outlines and sharpness. Correct any mismatch and compare again before extending the series.
2. **Motion.** Watch the transition at normal speed, then inspect its start, midpoint and end. Align joints when swapping arm art. Use movement or a brief transition that keeps the silhouette clear. Look for jumps, doubled limbs, gaps and abrupt cuts. Repeat in reverse and with an expression change alone. Still frames verify only the frames shown.
3. **Scene.** For script edits use `rendot_script_inspect` → `rendot_script_preview` → `rendot_script_apply` → `rendot_script_save`. Build and play the affected section. Compare frames before and after, including the next appearance after a background change. Check every listed variant and verify that bindings outside the episode remain intact.

Report the costume, adjustments made with settings, parts drawn, transitions seen in the game and anything unverified. Include a representative frame when available.
