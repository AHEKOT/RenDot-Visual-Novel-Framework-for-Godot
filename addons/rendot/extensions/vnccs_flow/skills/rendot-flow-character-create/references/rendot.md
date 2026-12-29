# Characters through RenDot MCP

Choose the operation that produces the requested result. The examples show individual call formats. Take names, coordinates and parameters from the current project.

| Task | Write operation |
| --- | --- |
| Pose, emotion, new part or motion for the current costume | `rendot_flow_modify` with the costume changes |
| Separate costume based on an existing one | `rendot_flow_variation` with `base` and a new `costume` |
| New character | `rendot_flow_create` with a new tag and first costume |

Use absolute artwork paths local to the editor. Canvas coordinates start at the upper left in pixels with Y increasing downward. L and R refer to the character. In front view the character's left eye appears on the right.

## Update an existing costume

After `rendot_project_inspect`, list tags with `rendot_flow_inspect({})`. Call again with the exact tag. Keep `revision`. Read `parameters`, `overrides`, `textures`, `sprites`, `poses`, `emotions`, `expressions` and `motion_attributes` from `costumes[name]`. Check shared actor settings and `aliases`. A numbered attribute in the script may resolve through an unnumbered alias.

### Hybrid Kirie costume

For a 3D body and 2.5D head, set `source` to the absolute Kirie run directory. Include one `model/*.mochi` head and a matching `model/export/*.payload` or `*-interactive.html` with embedded data. A direct path to `.mochi` imports only 2.5D. When replacing a rig, ensure poses use the new body joints and do not draw old limbs over it.

In `rendot_flow_inspect`, check `body.bones`, `body.parts`, `body.textures` and the selected costume's `parameters` ranges. To inspect a map, pass its name as `texture` to `rendot_flow_preview`. A replacement through `textures` must match the original dimensions.

Control turns and tilts with `yaw`, `lean` and `bend`. Drive joints through `parameters`, for example `{"UpperArm.L": 24, "Forearm.L": 65}`. For precise poses set `bones` inside `costume_poses`, for example `{"Hand.L": [0, 12, -8]}`. Each triple gives local X, Y and Z rotations in degrees with YXZ order. Sliders add offsets to this pose. Check the head and neck join, sleeve edges and finger positions in motion in full view and portrait.

### Tune sliders before saving

Get `rendot_flow_preview` frames for the same costume and time. Begin with the original appearance. Vary only the relevant parameters within the returned ranges. This example checks gaze direction and a raised brow.

```json
{
  "tag": "guide", "costume": "casual",
  "parameters": {"ParamEyeBallX": -0.25, "ParamBrowLY": 0.4}
}
```

Save the tested values once the expression matches. Here the pose controls head tilt and the independently selected emotion controls eyes and brow.

```json
{
  "tag": "guide", "costume": "casual", "revision": "REVISION",
  "costume_poses": {"lean": {"parameters": {"ParamAngleZ": 3}}},
  "costume_emotions": {
    "questioning": {"parameters": {"ParamEyeBallX": -0.25, "ParamBrowLY": 0.4}}
  }
}
```

Each `rendot_flow_modify` saves the model or actor settings. Updating a named preset replaces its whole definition. Retain any previous fields you still need. Use the new `revision` for the next write. Top-level `poses` and `emotions` apply to every costume. Top-level `parameters` pins values across the costume. Pass `null` for an individual parameter to unpin it.

### Alternate artwork or an independently moving part

Retrieve model art with `rendot_flow_preview` using `tag`, `costume` and `texture`. Check which parts share a texture. Prepare a clean variant based on this model using the [main procedure](../SKILL.md). For a new gesture, check the extra material beneath shoulder, cuff and other overlaps.

- **Same mesh and masks.** Register the variant file in `sprites`. Keep the original texture proportions and transparent margins. Map the layer to the variant within the preset. This can replace lips for one emotion. The `textures` field changes the source texture everywhere it is used.
- **New silhouette.** Add an independent part in `rig.layers` with its own `source`, `at`, `size`, `order` and `visible: false`. For a native layered model, specify role and joints. Set replacement visibility through `layers` in `costume_poses`. This affects all meshes of the given texture. Verify adjacent parts remain visible through the switch.
- **Imported costume.** For an added layer, set `attach` to an original texture ID whose meshes share a parent. The new layer gets its own mesh and follows that deformer. Check motion. If independent control is unavailable, identify and report the precise MCP limitation before changing the base. A top-level `source` replaces the whole rig.

Sample write for a costume with separate arm art, a prepared alternate pair and new lips.

```json
{
  "tag": "guide", "costume": "casual", "revision": "REVISION",
  "sprites": {"pressed_lips": "/work/pressed_lips.png"},
  "costume_poses": {
    "folded": {"layers": {"rest_arms": false, "folded_arms": true}}
  },
  "costume_emotions": {
    "tense": {"sprites": {"lips": "pressed_lips"}, "parameters": {"ParamBrowLY": -0.3}}
  }
}
```

### Verify a saved combination

Read the updated costume with `rendot_flow_inspect`. Use `rendot_flow_preview` for pose alone, emotion alone and both together without trial `parameters`. Emotion takes precedence for shared parameters. Inspect the PNG and compare with the original frame using the [visual checks](../SKILL.md#inspect-the-result-in-the-game).

Switching `layers` changes visibility immediately. To smooth a switch, move into and out of a common intermediate pose or use a suitable scene transition. This example shows a short transition for a visible character tagged `guide` on the main layer.

```rds
show guide casual folded tense
invoke stage.transition(Dissolve(0.18), target="actor:guide")
```

If two pairs of arms appear midway, move the arms closer together before switching drawings and finish the gesture afterward. Pinned preset parameters override corresponding clip tracks. Check arm and expression changes in the game, the return to neutral and changes of just one attribute. Watch the join in motion, masks, blinking and persistence of the other attribute.

## Create a character from a drawing

A single drawing produces a `drawing` layer with shared deformation. Prepare independent layers for eyes, mouth, arms or clothing that need separate motion. In this `rendot_flow_create` example replace the path and landmarks with those of your artwork.

```json
{
  "tag": "guide",
  "costume": "casual",
  "source": "/work/guide.png",
  "rig": {
    "landmarks": {
      "head": [512, 330], "radius": 175, "neck": [510, 510],
      "eye_l": [586, 355], "eye_r": [438, 355], "mouth": [512, 448],
      "shoulder_l": [715, 590], "elbow_l": [791, 848], "hips": [512, 1120]
    }
  },
  "poses": {"front": {}, "tilt": {"ParamAngleZ": 10}},
  "side_image": "side guide",
  "emotions": {"neutral": {}, "quiet": {"ParamAngleY": -4}, "squint": {"ParamEyeLOpen": 0.5, "ParamEyeROpen": 0.5}},
  "nonexclusive": ["squint"],
  "aliases": {"pleased": "smile"},
  "parameter_groups": {"gaze": {"look_left": {"ParamEyeBallX": -0.8}, "look_right": {"ParamEyeBallX": 0.8}}},
  "motions": {"Nod": {"duration": 1.2, "loop": false, "tracks": {"ParamAngleY": [[0, 0], [0.5, -12], [1.2, 0]]}}}
}
```

Supported artwork includes PNG, WebP and JPEG. The editor estimates proportions from opaque pixel bounds. For precise rigging provide the center of the head, half the face width as `radius`, neck center, eyes, mouth and joint centers. Paired `eye`, `shoulder`, `elbow`, `hip` and `knee` landmarks use `_l` and `_r`. The `hips` landmark sets the pelvis center. The whole drawing layer is named `drawing`.

## Create a layered model

Supply `tag`, `costume`, `rig.canvas`, `rig.landmarks` and `rig.layers`. Each layer has its own source. The following rig fragment includes one eye and a controllable accessory.

```json
{
  "tag": "pilot",
  "costume": "uniform",
  "rig": {
    "canvas": [1024, 1536],
    "landmarks": {"head": [512, 330], "radius": 175, "eye_l": [586, 355]},
    "controls": {"Badge": [0, 0, 1]},
    "layers": {
      "torso": {"source": "/work/body.png", "role": "body", "order": 0},
      "skin": {"source": "/work/head.png", "role": "head", "order": 1},
      "white": {"source": "/work/white.png", "role": "eye_l", "order": 2},
      "pupil": {"source": "/work/iris.png", "role": "iris_l", "masks": ["white"], "order": 3},
      "lash": {"source": "/work/open.png", "role": "lash_l", "order": 4},
      "shut": {"source": "/work/shut.png", "role": "closed_l", "order": 5},
      "badge": {"source": "/work/badge.png", "at": [320, 722], "role": "accessory", "pivot": [350, 728], "order": 6, "bindings": {"Badge": {"rotate": 16, "move": [5, 0]}}}
    }
  }
}
```

- Set `at` to the top left corner of a layer and `size` to the desired width and height. Defaults are [0, 0] and the source size. For a parts sheet, `region` selects a cell by x, y, width and height. Alpha margins are trimmed while preserving position.
- Higher `order` draws closer to the viewer. The `masks` field lists layer names, `invert` reverses a mask and `multiply` enables multiplication for shadows. The `depth` field controls depth during head turns.
- Body roles include `body`, `clothes`, `accessory`, `arm_l`, `arm_r`, `leg_l` and `leg_r`. Assign matching roles and joints to sleeve and arm. Use `figure` for a single figure.
- Head roles include `head`, `face`, `cheek`, `hair_front`, `hair_side` and `hair_back`. Set the hair root with `pivot`. Assemble each eye with `eye`, `iris`, `lash`, `closed` and `brow` plus the side suffix. Assemble the mouth from the interior `mouth` and lines `lip_top`, `lip_bottom` and `lip_closed`.
- Use `controls` for custom channels as triples [minimum, initial, maximum]. Choose unique names outside the built-in Param group. Set `move` displacement, `rotate` in degrees, two-axis `scale`, `opacity` and falloff `radius` relative to `pivot` in `bindings`. Multiple layers can follow one channel.
- Use `motions` for named clips. Times in seconds must increase strictly within `duration`. Choose values within the ranges returned by `rendot_flow_inspect`. The new rig includes `Idle`. Remove a custom motion by setting its name to null.

## Animated dialogue portrait

To show the model in the existing side sprite slot, derive `side_image` from the speaker's image tag. For `image_tag = "pilot"`, use `"side_image": "side pilot"`. Set width and height before UI scaling in `portrait_size`. For each costume set `portrait_crop` to four canvas fractions for left, top, width and height. Start with `[0.30, 0, 0.40, 0.32]`. Check hair, shoulders and boundaries during turns. Map existing lines through `side_emotions`, for example `{"pleased":"smile"}`.

Use one tag for model, portrait and character. Set costume, pose, emotion, gaze and motions in dialogue. For example, `p uniform smile nod idle "Hello."` displays a portrait when the model has those attributes and speaker `p` uses tag `pilot`. To choose a costume before the first line, use `invoke stage.set_tag_attributes("pilot casual smile")`. Commands `flow.play`, `flow.set` and `flow.reset` accept the tag `pilot`. A portrait alone does not require `show`.

## New costume

To give the pilot a new jacket, pass this object to `rendot_flow_variation`.

```json
{
  "tag": "pilot", "base": "uniform", "costume": "jacket", "revision": "REVISION",
  "rig": {"layers": {"torso": {"source": "/work/jacket.png"}, "badge": {"at": [315, 720]}}},
  "parameters": {"Badge": 0.4}
}
```

Next call `rendot_flow_modify` with `tag`, `costume`, the new `revision` and only the data to change. Setting an entry to null deletes a layer in `rig.layers` or unpins a value in `parameters`. A replacement by ID in `textures` keeps the original mesh and requires the exact texture dimensions. This works for imported models too. To inspect a texture pass `tag`, `costume` and `texture` to `rendot_flow_preview`.

## Scene frame and script

Before editing, call `rendot_playtest_inspect` with `action: "list"`. For a separate run use `rendot_playtest_start` with an entry that reproduces the desired state. Locate your `session` and `player` in the list. Use them to get a `snapshot` and `screenshot` via `rendot_playtest_inspect` at the target line. After saving and calling `rendot_project_build`, compare the same line with the same framing.

Check the reference frame shows the intended source. A registered Flow actor already takes precedence over a static sprite with the same tag. In that case use an original game frame or reproduce the original drawing separately with matching resolution, transform and crop. State which reference you used.

Placement of the full-body actor comes from `show`. Check `at`, anchors, `xpos`, `ypos`, `zoom` and transparent canvas margins. Adjust the affected appearances using visible landmarks if needed. The `portrait_size` and `portrait_crop` settings apply only to portraits.

Example pose check through `rendot_flow_preview`

```json
{"tag": "guide", "costume": "casual", "pose": "tilt", "emotion": "smile", "motion": "Nod", "time": 0.5, "parameters": {"ParamEyeBallX": -0.6}}
```

Omitting `motion` gives a static pose. Open the panel to inspect physics over time. Compare the result with the same parameters in the scene.

For a character with alias `g` and image tag `guide`, check the same attributes on stage and beside the text box.

```rds
show guide casual smile tilt idle at center
g nod idle "Hello."
g look_left "Look over there."
g @ squint still "See it?"
g look_right null "How about now?"
hide guide
g casual smile nod idle "I'm here."
```

Find motion attributes in `costumes.<costume>.motion_attributes`. Write them in playback order. Only the last motion repeats when `loop: true`. Changing pose or emotion preserves animation time. Use `still` to stop and `null` to clear the primary emotion. Changes after `@` last until the end of the line.

Use `nonexclusive` for emotions that combine with the primary expression, such as blushing. Remove them individually by prefixing their name with a minus. Use `parameter_groups` for independent groups such as gaze and torso position. Map old stage and portrait names in `aliases`. For precise values use `invoke flow.set("guide", {"ParamAngleX": 4, "ParamEyeBallX": -0.6})`. Clear one parameter with `None` or all with `invoke flow.reset("guide")`.
