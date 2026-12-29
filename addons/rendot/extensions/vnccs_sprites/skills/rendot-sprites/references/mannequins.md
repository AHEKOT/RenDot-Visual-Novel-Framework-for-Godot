# Pose Studio mannequins for human review

Use the chat's native `rendot_sprites_pose` tool directly in graphical Godot. All project reads, story reads, pose changes and reviews must use visible RenDot MCP calls. If a required tool is missing, stop and report its name. Never use a shell, script, local solver, file edits, manual stdio or HTTP calls, or a proxy tool to perform this work. Keep drafts outside the requested scope intact. Do not call `rendot_sprites_setup`, `rendot_sprites_submit` or `rendot_sprites_retag` to prepare mannequins.

## Identify every use

1. Call `{"action":"list"}` with optional `character` (alias or stage tag) and `costume`. Repeat with the same filters and `offset` set to each `next_offset` until null. Keep the returned `version`, `bones` and exact IDs, including spaces and variant numbers. The list includes existing and missing stage sprites. Match the requested act or route by source locations.
2. For **every** selected ID, call `context` with `version`, `id` and each zero-based `occurrence` from 0 through `occurrences - 1`. Use `context.file`, `label`, `line`, `branch`, `possible_arrivals` and the event marked `sprite_here` to locate each moment. Check existing `draft`, `rotations` and the saved image before changing it. Request `geometry:true` on the working occurrence to get the current mannequin and measurements together.
3. One ID has one saved pose and expression across all uses. Check uses outside the requested scene too. If two routes demand incompatible gestures, identify the affected lines and explain the conflict. Use a shared gesture only if it works in both. Leave conflicting IDs untouched until the user authorizes separate story variants. Continue with compatible IDs.

For example, after locating a use, pass its exact file and label to `rendot_script_inspect`. Keep the sprite `version` separate from the script `revision`.

| Tool | Example arguments |
| --- | --- |
| `rendot_sprites_pose` | `{"action":"context","version":"version-from-list","id":"guide angry1 uniform","occurrence":0,"geometry":true}` |
| `rendot_script_inspect` | `{"action":"graph","label":"gate","offset":0}` |
| `rendot_script_inspect` | `{"action":"read","path":"story/gate.rds","label":"gate","limit":200}` |

## Read the full story before posing

**Read the complete requested story, act or episode, including its branches. A few nearby lines, a tag or the `context.events` window are insufficient.** For a single sprite, read the entire scene of every occurrence, from setup through aftermath. Follow links into other scenes whenever they establish motivation, physical state or consequences. Read earlier material until you can explain what led to the action and what the character knows at this instant.

- Use `rendot_script_inspect` with `action: read` and `label` or `path`. Pass each `next_line` as `line` with the same target until null. A label read stops at the next label. Continue across files and labels. Use `symbols` and `graph` with `offset` / `next_offset` to trace arrivals, choices, calls, returns, jumps and shared endings. Check dynamic destinations in the source. If `rendot_script_inspect` is unavailable, report the missing tool and stop.
- The pose index uses saved scripts. Script inspection can return an open draft. Check `draft` and `disk_conflict`. Resolve discrepancies against the saved version without silently saving the user's edits. If the relevant story is inaccessible, identify the gap and defer the affected pose.
- Trace narration, stage directions, blocking, speaker and listener positions, entrances, exits, costume changes, inherited attributes, temporary expressions and prior or subsequent poses. Keep alternate paths separate. Reuse a scene reading across IDs when the source is unchanged.
- For each moment establish **cause → intention → visible action → next reaction**. Note the source location, addressee, direction of attention, occupied hands, props, support foot and emotional shift. Distinguish a spoken line from what the character is trying to conceal. Avoid giving a character knowledge from a later reveal.

## Understand the character before choosing a pose

Use the current project's brief, character information, story and available approved art. For mannequin work use the user's supplied material and RenDot MCP. Compare the character at rest, reacting in a similar situation and in the preceding shot when available. Treat the following as questions to answer from evidence, without creating a separate file or pausing for a questionnaire.

- **Age and movement.** Check the established age or life stage for this scene, including time skips. Consider how this person moves, their training, energy, mobility, injuries and fatigue. Match the actual head-to-body ratio, limb length and joint reach of the current design. A short forearm may need the elbow raised to reach the cheek. An older athlete may stand straighter than an exhausted young adult. Avoid defaulting to an age-based slouch, bounce or gesture. Never infer an exact age from stylized features.
- **Temperament and relationships.** Establish how much space this person usually takes, whether they hold eye contact, how they handle their hands, and what they try to conceal. Compare reactions in private, in a group and around this particular listener. Familiar habits help recognition. Use a break in those habits when the scene earns it.
- **Appearance and costume.** Check build, stance, habitual asymmetry, hair, headwear, eyewear, silhouette, shoes, sleeves and occupied hands. Recheck each costume. Leave room around thick clothing, avoid hiding a hand in long hair, keep important features readable and place the fingers on a reachable surface. Preserve established mobility aids and physical constraints. Flag anything the available rig cannot depict.
- **Style and scale.** Compare the neutral face, characteristic eye and mouth shapes, usual degree of exaggeration and stage framing. Use this project's visual language. If a detail is unknown, use a comfortable resting posture consistent with what is known. State material uncertainty instead of inventing a trait or silently changing character settings.

For the current beat, compare a quiet response with a more active one. Choose the simplest physically comfortable action that conveys this person's intention to this listener at this instant. Prefer a gesture the character can enter from the prior stance and leave for the next one. Keep this decision with the current ID and submit it directly through MCP during mannequin work.

For example, three characters hear “You're late.” A reserved student trying to pass unnoticed draws one elbow close and touches a cuff. A confident colleague who expected the complaint stays balanced and raises one brow. An exhausted veteran who has just run upstairs lets the shoulders drop and pauses for breath. Change the listener or the stakes and reconsider the choice, even for the same person. These are possibilities, never age or profession templates.

## Choose the pose from the scene

Match the character's usual stance, foot spacing and gesture size unless the action changes them. Keep the head and both feet visible unless the author requests a crop. Preserve in-game scale and floor placement independently of camera framing. Adapt seated or crouched story actions to standing body language unless the user requests another stance.

When the body carries the beat, choose one action the viewer can recognize with the face covered. When only the face changes, let the posture hold. Identify which hand leads, which supports it and which can hang loose. A listening beat can leave both hands down. Strong emotion can come from stillness, recoil, or a sudden loss of tension. Speech alone gives no reason to reach. Extend a hand toward the camera only when the scene establishes a target there and the character actually reaches, offers, pushes or blocks.

Use these comparisons from the [PoseStudio standing library](https://huggingface.co/Totemistyk/General_Poses_PoseStudio/tree/main) as visual references. Study the silhouette in the intended camera view. A library pose includes its own camera, body placement and model rotation. Copying joint values alone can produce a different image in RenDot.

| Situation | Construction | Check in the stage view |
| --- | --- | --- |
| Listening or absorbing news | In **Standing**, hands fall beside the thighs at slightly different distances. In **Contrapposto**, shift the pelvis toward the loaded leg and release the other knee. | The supporting foot sits under the weight. The free shoulder settles. Hands stay below the hips. |
| Challenging someone | **One Hand on Hip** puts the palm against the waist and sends the elbow sideways and slightly back. Let the other arm hang. | A clear triangle opens between arm and flank. The wrist meets the waist without folding over. |
| Withdrawing or holding back | In **Arms Crossed**, stagger the forearms in height and depth. Set one hand on the opposite upper arm and tuck the other under it. **Standing - Hands Behind Back** keeps the front quiet. | Both arm paths make sense, including any hidden hand. Avoid two parallel forearms hovering in front. |
| Startled or retreating | In **Slight Lean Back**, the chest draws away while the pelvis counterbalances and the arms fall. | The reaction is visible in the torso. Check that the feet still support it. |
| Reaching for an actual target | **Arms Extended Forward - Side View** shows the full reach in profile. In a front view, turn the upper body toward the target and offset the elbow. | A palm covering its own forearm can look detached. Separate the projected elbow and wrist or choose a closer gesture. |

For a series, keep the support foot, screen direction and occupied hands consistent through one action. Change the silhouette when the intention changes. In a run of similar reactions compare the last verified images with faces hidden. Repeated palms toward the viewer, paired bent elbows or the same broad stance are reasons to reconsider the action. Preserve a deliberate hold when the scene calls for one.

## Build and correct the mannequin

1. **Balance first.** Use character left and right. Place the supporting foot, align the knee with the toes and settle the pelvis over the support. Let the free foot sit a little ahead or behind. Check both soles and the line from the chest through the pelvis to the ground. Avoid a wide symmetrical stance by habit.
2. **Turn the body.** Let the rib cage respond to the addressee. Distribute the bend through the spine, soften the shoulder line against the pelvis, then turn the head. Keep the neck free. A raised shoulder, a dropped chin or a recoiling chest can carry the action before either hand moves.
3. **Choose a contact or resting place for each hand.** For hurt, bring the right palm across to the outside of the left upper arm with the right elbow low near the ribs. For thought, place one forearm across the abdomen to support the opposite elbow, then bring the knuckles near the lips. For a question, try one low palm just outside the waist with the elbow beside the ribs. Leave the other hand at the thigh unless it has a job. Allow depth for sleeves and hoods.
4. **Place the elbow before aiming the hand.** Adjust the clavicle and upper arm to place the elbow, then bend and turn the forearm to bring the wrist to its landmark. Keep the gesture mostly across or alongside the body in the camera view. Set the palm with the forearm and wrist together. Let the fingers curve in a loose group with staggered tips and the thumb opposed naturally. At a contact, align the palm and fingers with the surface.
5. **Use the visible MCP draft to correct the result.** If a hand looks oversized or the forearm vanishes, take depth out of the upper arm and move the elbow sideways. If a hand floats off a sleeve, correct the elbow and forearm until the wrist reaches it. If the hand sinks into the torso, move the elbow clear before adjusting the fingers. If a supposedly passive arm points forward, restore its relaxed chain. If a gesture still reads incorrectly, simplify it and review the new PNG. A fluent pose description and a successful save cannot establish visual quality.

## Read mixed emotions from the scene

Treat the single story tag as a starting point. For each numbered variant, read the lead-in, the line or silence, the listener's response and the character's next move. Check the author's concept and every other use of that ID. Ask what the character is trying to communicate, what they are still working out and what slips through despite their composure. A question can be curious, tentative, teasing or accusatory. Let the relationship and the stakes decide. Keep the original tag and number in the script.

Choose the expression that dominates at this instant and the quieter feelings the scene supports. Give each a visible cue in one still face. A mouth can remain composed while the brows ask a question and the eyes hesitate. Keep the gaze on the intended listener when eye contact matters. Use a single reading when it explains the whole moment. Avoid combining successive reactions or importing an emotion from another branch.

For example, at the meal after the bathroom scene, `alina neutral2 shelter` reacts to Max with a questioning hum. Her mouth is full, so her eyes have to ask the question while her face stays mostly neutral. A slight difference in brow height carries the question, a small pinch between the brows betrays uncertainty and a steady, searching gaze suggests she is thinking it through. Keep the lips softly closed. Check that the same face also works in the other appearances before adding details specific to eating.

```text
The character looks thoughtful and mildly puzzled, one brow lifted a little higher than the other, inner brows drawn slightly together, eyes studying the listener under relaxed lids and lips softly closed in a level line.

Emotion Tags: neutral, questioning, thoughtful, slightly_confused, uneven_eyebrows, furrowed_inner_brows, attentive_gaze, relaxed_eyelids, closed_mouth
```

Compare the full preset against these cues. If it loses a meaningful undertone or adds a conflicting signal, write one custom `emotion` in the [Emotion Studio format](#use-vnccs-emotion-studio-expressions). Keep the sentence and cue tags consistent. Read them back without the script tag and check that the intended blend still comes through. Reassess the next variant from its own context.

## Calibrate facial acting to the art style

Start with the neutral face of this design and the strongest comparable expression already established in the project. Decide what the character feels, how much they allow the listener to see and whether the sprite captures the first reaction, a held look or recovery. Use the same judgment when selecting a preset and when writing a custom expression.

For anime artwork, a small exaggeration helps the face read at dialogue size. Emphasize one feature such as the angle of a brow, opening of the lids or curve of the mouth. Let the other features support it. Already large eyes may need only a change in the upper lid. If the body recoils strongly, a fixed gaze and a closed mouth can carry the face. A composed character may show a flash of surprise through the eyes while holding their posture.

- For ordinary dialogue, keep the response within the character's everyday range. A raised eyebrow and a sideways glance can express doubt with the mouth at rest.
- For a clear emotional shift, make the change legible in silhouette or facial shape. If the reaction disappears at display size, strengthen the most informative cue first. Avoid piling on intensifiers.
- Reserve extreme distortion, wide-open mouths, streaming tears, shaking, sweat drops and comic symbols for moments supported by both the scene and the project's style. If a routine line reads as panic or melodrama, soften the strongest cue or release a redundant gesture.

Compare the result with the neighboring shot at the intended viewing size when artwork is available. Check that the expression still looks like this individual, fits their age and design, and leaves room for stronger moments. A change in art direction calls for fresh calibration.

## Use VNCCS Emotion Studio expressions

Read every page of `rendot_sprites_pose` with `action: emotions` and `next_offset`. Compare the **full** descriptions to the specific instant in the story. For example, `shocked` has raised brows and an open mouth, while `shocked-silence` fixes the eyes and presses the mouth closed. Choose the eyes and mouth the scene needs. A story tag or number alone cannot make this choice.

- For an existing match, send the exact returned `preset` alone on the mannequin item. RenDot combines the original VNCCS `natural_prompt`, a blank line and `Emotion Tags: ` followed by the catalog's `description`. The MCP catalog exposes this whole block as `description`. Keep it intact. If a built-in preset returns only tags, report the incomplete catalog before using it.
- For a custom face, send only `emotion` with the same two-part English text. Write one direct sentence naming the reaction and its visible evidence. Pick a decisive brow shape, gaze and lid opening, then a precise mouth shape and tension. Add a blush, tears or a clenched jaw only when visible and motivated. On the next paragraph use `Emotion Tags: ` and comma-separated matching cues. Keep the prose and tags consistent about open or closed eyes and lips, direction of gaze and intensity. Avoid stacks of weak qualifiers, backstory, body movement, camera, costume and identity.
- For a pose-only correction, omit both fields. Never send both. In Advanced, read back `context.draft.preset` and `context.draft.emotion` and check the complete text, including the blank line and tag line. The mannequin has a neutral face. Only a generated sprite can confirm how the model rendered the expression.

For example, the built-in `shocked-silence` entry resolves to the following text. In a mannequin request send `"preset": "shocked-silence"` and leave `emotion` out.

```text
The character is shocked silent, with wide fixed eyes and a tight closed mouth.

Emotion Tags: shocked, wide-eyed, closed_mouth, expressionless
```

A custom expression for a reserved character who hears an unexpected answer and keeps listening can use the following value of `emotion`.

```text
The character looks surprised, with lifted upper lids, gently raised brows and lips held together in a small, still line.

Emotion Tags: surprised, widened_eyes, raised_eyebrows, closed_mouth
```

If the same character starts to question the answer, change the brow and gaze while retaining the closed mouth.

```text
The character looks skeptical, one eyebrow arched above a sidelong glance and the lips pressed into a level line.

Emotion Tags: skeptical, raised_eyebrow, sideways_glance, closed_mouth, pressed_lips
```

Use actual line breaks in the field, encoded as `\n\n` in a JSON string. Do not add an `Emotion:` prefix. In prompt-only or direct generation, supply the full two-part text in `emotion` for both catalog and custom expressions. RenDot adds the story tag separately on the direct path. The numbered sprite ID never belongs in the expression.

## Frame the finished performance

1. Read the author's requirements for the series, the character's registered `vnccs_frame` metadata in `feedback.frame.author`, the saved camera and costume reference. Honor the author's resolution, aspect, scale, placement, composition and pixel budget. A manually framed pose is protected. Keep its camera by omitting `frame`. When a requirement conflicts with an existing lock, report the conflict. Never silently replace a locked camera.
2. Decide what the character does before considering output size. Use the scene, age, appearance, personality, mobility, clothing and continuity. Never open the arms, increase gesture size, move the feet or add movement to use a wide frame. Never tuck an arm, squeeze a silhouette or change the action to improve fill. A wide format is not a reason to design a wide gesture.
3. Start with the author's frame, otherwise portrait (640 × 1536). Pass `frame:{"auto_frame":true}` on a solve to fit the finished silhouette. Reserve only the necessary space for costume features the mannequin lacks. Fractions `margin_left`, `margin_top`, `margin_right`, `margin_bottom` are measured from the output edges. A hood may require extra headroom. A hat brim may require lateral space. Inspect the actual reference before deciding. Do not reuse the largest margins in a whole series.
4. Widen only when an independently justified pose or costume would lose useful detail in portrait. Supply `allow_widen:true` and a concrete English `reason` for that shot. Do not use boilerplate, generic variety, or a previous sprite's dimensions. Godot compares projected detail at the same pixel budget and protects the portrait if the gain is negligible. A stated author format takes precedence, including an explicitly wide format. Do not raise the megapixel budget to make a wide proposal look better.
5. Optional `width` and `height` set the camera raster together (64–4096, multiples of eight). `megapixels` sets the inference budget (1–4). Omitting it uses the editor's generation setting. Generation can round dimensions to model requirements. `auto_frame:false` keeps the camera, `zoom` sets the magnification, and `offset_x` and `offset_y` shift the subject in pixels right and down. Use revision-only edits for framing corrections. Do not replace the acting.
6. Read `feedback.frame` and check bounds, actual edge margins, silhouette fill estimate, head and hand sizes in capture pixels, clipping and the effective detail ratio relative to the fitted portrait. Fill is diagnostic. Empty space inside an intentional gesture is legitimate. Inspect the PNG and explain any widening with the specific constraint and gain. Reconsider a frame that leaves the face or hands too small.
7. Use `locks.bones`, `locks.chains` (a wrist or foot name) and `locks.points` (skin picks, joints or tips) to protect approved parts. A moved lock prevents saving. Use the measured signed `palm_facing` in a hand intent only when the gesture needs a specific view of the palm, from −1 facing away to +1 facing the camera. Keep the intended finger direction, wrist location or elbow region where needed. With `whole_hand:true`, request `parts` such as `["palm","thumb"]` or `min_area_cm2` when a single touching digit would be insufficient. Review per-part area and gap estimates and penetration. They describe mannequin skin.
8. For an existing pose the solve returns its camera image and a paired comparison, original on the left. Requested hand views are also paired. Show these in the reply using the MCP image blocks and the returned `review_views[].preview_file` when available. Resolve the returned project-relative path for display only. Keep temporary previews clearly separate from saved poses. Review one proposed action. Do not run a contest between alternative poses.

### Stable placement in a series

Keep the character's logical canvas, reference standing height and floor origin consistent. The character resource can specify a Dictionary metadata entry named `vnccs_frame` with fixed frame controls, `allow_widen:false`, or `logical_width`, `logical_height`, `standing_height`, `anchor_x` and `floor_y` in stage pixels. An explicit author width and height are binding. Never modify character settings to bypass a constraint.

Check generated results in **Sprites → Stage** at the game's default bottom-center position. Use **Overlay** to compare the preceding pose. Check the floor, reference scale, leaning and intentional motion. Stage review does not execute scene-specific transforms. Import bakes the placement into a single PNG. Keep the existing canvas when regenerating. Use a sprite from the same character and costume for a new pose. Raised hands, hats and crouching must not resize the actor.

## Place and check precise contacts

Use the native `rendot_sprites_pose` tool for every step in Godot. Choose the acting and the contact yourself. Do not substitute a gesture library for character direction. Keep a single ID visible throughout the edit. Do not stage solutions offline.

1. Use the working `context` with `geometry:true`. Keep the story `version` and the mannequin's separate `pose_revision`. Report a missing revision or unavailable tool immediately. Never invent an anchor.
2. Show the returned PNG as a view of the current mannequin. The report contains joint locations, skin tips keyed by distal bones, hand axes, bend angles and image dimensions. Model coordinates are in cm before staging, +X to character left, +Y up, +Z forward. Pixel coordinates start at the top left of the returned PNG. Projected joints can be hidden.
3. For a surface pick, use `inspect` with `id` and `version`. If needed, set `view` with relative `yaw`, `pitch` in degrees, a `zoom` multiplier and a `focus` point. Keep the same view when picking. Send `picks` as an array of [x,y] pairs in **original image pixels**. For each hit reuse its exact `anchor` with triangle and weights. The ray hits the nearest visible surface. Check the reported bone, normal and depth. Use another angle if a hand obscures the intended surface. A surface anchor follows deformation. Re-pick after changes to the model or reference.
4. A point can be `{"bone":"hand_r"}` for the wrist, `{"tip":"index_03_r"}` for the right index fingertip, an anchor from a pick, or `{"cm":[x,y,z]}` for a fixed destination. Use a skin pick for the finger pad or palm. A joint center is inside the mesh. Compare arbitrary point pairs via `measure`. Request `clearance` for pairs of bone names, e.g. `[["index_03_r","head"]]`. These are signed, sampled distances from the first segment's skin to the second. Negative values suggest overlap. Null means no sample in the search range. A clear sample cannot prove the entire body is collision-free.
5. Copy `pose_revision` into `edit.revision`. Call `solve` with the same ID, story version and a single item. Every trial starts at the saved mannequin. Show the primary PNG and all requested views immediately as unsaved previews. Use `inspect` to examine an exact change without a hand search, or for extra picks. Keep the expression unless a change is requested. Refresh stale revisions.

### Judge the hand in context

- Choose the gesture from the scene. Use an anatomical target or pin for each important contact. A goal with the full upper arm, forearm and wrist lets Godot search for a comfortable elbow and roll around that goal. An explicit `hands` entry gives that arm permission to move even without a goal. Leave unrelated limbs alone. For an exact joint edit omit hand intents and use only the required joints.
- If direction matters, supply `palm_normal` or `finger_direction` in model coordinates for that hand. Limit exploration with `rotation_freedom_deg` and `elbow_freedom_deg`. Use small ranges for a settled contact. Inspect `feedback.search` for displacement and `feedback.comfort` for joint load. Treat strain as a prompt to check the pose. For a blocked joint, reposition the shoulder, elbow or target instead of forcing the wrist.
- `feedback.screen` uses the sprite camera. Positive `thumb_rise_px` means the thumb appears higher than the little finger. A negative or near-zero value can be equally natural. Finger curl, camera angle and foreshortening all affect it. **Omit `thumb_above_pinky` and `tilt_deg` by default.** Only request an order (`true` for above, `false` for below) or tilt when the specific shot needs it. Never apply it to a series or use it to diagnose joint strain.
- For a two-hand heart, check the thumbs meeting at the bottom, index fingers meeting at the notch and clear space inside the heart. The thumbs can be below the little fingers. Use paired fingertip goals and check both hands together from the front and at an angle. Do not impose a finger order or automatic finger separation. For a supporting hand, check the palm, thumb and nearby fingers against the supported limb and leave room for the costume.
- Use `contacts` for additional surface checks, for example `[{"from":"hand_r","against":"lowerarm_l","whole_hand":true,"gap_cm":0.4,"tolerance_cm":0.2}]` when the sleeve needs a little space. This tests the closest sampled area. Inspect `feedback.contacts` and the actual images for a convincing grip. Adjust the goal for placement. Surface estimates exclude fabric.
- The default solve views are the sprite, a comparison when a saved pose exists, an angle and both hands. Request only useful extra `views`, for example `["angle","left_hand"]`. Check the silhouette, wrist and fingers at both scales. If `feedback.met` is false, inspect missed goals, gaps, warnings and screen constraints. Change the approach or drop an unintended constraint. Never report a preview as a saved draft.

### Control only the requested joints

- `edit.local` sets absolute local XYZ degrees for individual named bones. `shift_cm` displaces the pelvis. `roll_deg` uses `l` and/or `r` to twist around the elbow-to-wrist axis. All three precede the goals. For a face-only change, supply just `edit.revision` with the item-level preset or custom emotion.
- Each `goals` entry has a moving `point` and a list of allowed `joints` on its parent chain. Specify `to` to track a second point. Without `to`, the goal holds the original position before edits. Add `delta_cm` for a displacement or clothing allowance. Specify `pole_cm` as an absolute point defining the elbow or knee bend plane. Allow both limb bones for two-bone IK. Include the wrist to preserve the hand's orientation or give a `direction` from the wrist toward the moving contact point. Use a direction vector in model axes.
- For fingertip contact, pick the desired surface in a close view. Set `point` to the chosen tip or pad, `to` to that anchor and allow the upper arm, forearm and hand on that side. For a tip or skin anchor against a different skin triangle, inspect the signed segment gap even if the point error is zero. To request contact explicitly, set `gap_cm: 0` on that goal. Positive values leave space for clothing. `lift_cm` reports the applied normal offset, `anchor_distance_cm` the final distance to the picked point and `error_cm` the residual to the offset target. Without `gap_cm` the solver only reports collisions. Choose a reachable approach from the character's stance. Keep the elbow clear and confirm the fingertip from a second angle. For elbow movement with the wrist fixed, pin the wrist and supply a different pole. To turn the torso while staying planted, list the trunk changes under `local` and pin both feet and any required hand contacts.
- For a grasp, place the palm against a chosen patch first. Use `fingers` with one entry per selected `tip`, a distal bone name. `curl` and `spread` are 0–1. Adding `against` with the target bone name stops each finger independently at the first sampled contact or `gap_cm`. Put the thumb on the opposite side. Check fingers individually and allow for fabric. The underlying mesh represents the mannequin only. Resolve an initial intersection by repositioning the hand first.
- `feedback.goals` gives actual position, remaining displacement and error in cm. The default goal tolerance is 0.25 cm. `feedback.fingers` shows travel and estimated gaps when requested. A missed contact requires another choice of geometry, permitted joints or approach. Use `require_contact:true` to keep a missed goal or finger contact from replacing the saved pose. Diagnostic warnings never authorize unrelated corrections.

Example of a small displacement with an explicit choice of movable joints. Replace the ID and both revision strings. Choose the direction and amount for the specific shot.

```json
{
  "action": "solve",
  "id": "guide angry1 uniform",
  "views": ["angle", "right_hand"],
  "version": "version-from-list",
  "items": [{
    "id": "guide angry1 uniform",
    "edit": {
      "revision": "pose-revision-from-context",
      "goals": [{
        "point": {"bone": "hand_r"},
        "delta_cm": [0, 2, -1],
        "joints": ["upperarm_r", "lowerarm_r", "hand_r"],
        "tolerance_cm": 0.2
      }],
      "require_contact": true
    }
  }]
}
```

## Prepare one visible draft at a time

Work on one unique ID in story order. Test-only requests end after visible review of the temporary solve, with no writes to the queue. When saving a reviewed candidate, call `rendot_sprites_pose` with `{"action":"prepare","id":"guide angry1 uniform","version":"version-from-list","solution_id":"token-from-solve"}` and omit `items`. This saves the exact reviewed snapshot. The editor keeps one solution for up to 15 minutes. Solve again after another solve, a restart or a change to the story or source pose.

For a straightforward edit with permission to save, use `prepare` with `include_preview:true`, the reviewed `version`, the ID and one item. A missed constraint returns an unsaved preview. For any new item choose one input below. Inspect the result before moving on. Never stage a series offline.

- **Incremental `edit`.** Use the [contact controls](#place-and-check-precise-contacts) for a partial adjustment. Other local rotations and the saved camera stay in place.

- **Direct MCP joint control with `rotations`.** Use exact names from `list.bones` and finite local `[x,y,z]` degrees in XYZ order from MakeHuman rest. In that frame +X points to character left, +Y up and +Z forward. A parent rotation carries its children. Set the torso and shoulder before the elbow, then wrist and fingers. Omit relaxed arm and hand joints. Explicit zero angles produce the spread rest arms with elbows already bent about 45°. Other omitted joints return to rest.
- **Text control with `pose`.** The configured PoseScript service receives a complete English body description, up to 2,000 characters. Describe both legs and arms independently, including the hands. Keep expression, identity, costume and background out of the pose. This step requests joint rotations only.

For a local arm gesture, `upperarm_r` positions the right elbow, `lowerarm_r` positions the wrist, and `hand_r` orients the palm. Use the corresponding `_l` joints on the left. If the hand lands inside the body, adjust the shoulder and elbow for clearance before turning the palm. Turning the wrist alone cannot move the wrist joint out of the torso. Use the digit bones from `list` for individual fingers.

Only for a full reset using `rotations`, to relax one whole arm, start with the full saved map. Deliberately omit only that side's upper arm, forearm, hand and finger entries to restore their automatic resting pose. Keep the opposite side and the rest of the body intact. Check the clavicle separately if the shoulder still lifts. Never zero the arm chain to make it hang.

Replace the example ID, version and preset with values returned by the project. Send a separate call for every subsequent sprite.

```json
{
  "action": "prepare",
  "version": "version-from-list",
  "items": [
    {
      "id": "guide angry1 uniform",
      "pose": "Standing with weight on the right leg, left knee relaxed, left foot a little ahead. Hips angled right, chest turned toward the visitor, chin level. Right elbow bent outward and slightly back, right palm resting against the waist, fingers together along the hip. Left shoulder low, left elbow soft beside the ribs, left hand hanging beside the thigh, palm inward and fingers loosely curled.",
      "preset": "angry"
    }
  ]
}
```

If the reply is already `ready` with its saved PNG and draft, review it immediately. For an asynchronous preparation only, poll `{"action":"status","include_preview":true}` until the current ID is `ready` or `failed`. On a lost reply, read `status` and that ID’s `context` before retrying. On failure, identify the failed joint or other cause and correct only the current ID. Refresh the list and affected contexts if the version, source or user edits changed.

## Inspect the actual images and correct defects

1. After `ready`, verify the returned ID. Read `context` if the saved PNG or draft is missing or if you need exact joint rotations. Show the saved PNG from MCP `content` in chat and inspect it alongside `structuredContent.draft` and any requested contact feedback. If the preview is missing, stop and report the visibility problem. Count a pose only after this readback and review. Give the ID and verified count before preparing the next sprite.
2. Inspect the figure at sprite size and both hands enlarged. Trace each shoulder through elbow, forearm, wrist, thumb and fingertips. Look for inward twists, backward elbows, pinched wrists, palms facing the wrong way, fingers entering hips, forearms disappearing into the torso, floating contacts and cropped feet. A hand in front of the chest can be intentional. Check depth in a side or oblique view in Pose Studio when available. Flag uncertain depth if only the front PNG is accessible. The automatic check catches some deep intersections and folded wrists only.
3. Compare adjacent poses, screen direction, hand occupancy, balance, framing and expression against the full scene. Check whether this person could comfortably hold the pose in this costume, whether the gesture fits their habits and whether its intensity suits the line. Correct visible defects before handing off. Prefer a revision-checked `edit` for a correction. A full `rotations` or `pose` submission can reset omitted joints and framing. Check the updated image again.
4. After the last pose, repeat `list` with the original filters and pagination. Match `prepared` against the requested IDs. Report the verified count, corrections and any remaining doubts. Never describe planned, pending or uninspected poses as complete.

## Leave the user in control

Each saved draft opens under **VNCCS Connector → Sprites → Advanced**. Use the arrows to review, click the mannequin to edit in **Pose Studio**, and close to save. **Pose ready** finds all prepared drafts, including earlier IDs in the series. Review the exact selection and count. While prepared, preset and custom edits affect the draft. Outside this status, choosing a preset can retag the saved story.

Stop for user review. The user launches **Generate** or **Regenerate** for one sprite or **Generate Prepared (N)** for the reviewed queue or selection. Acceptance and **Import Accepted** remain separate. Keep generation, import and script edits out of the preparation task.
