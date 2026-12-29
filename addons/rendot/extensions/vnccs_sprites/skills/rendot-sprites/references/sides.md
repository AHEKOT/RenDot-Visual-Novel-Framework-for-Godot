# Dialogue portraits in Sides

Use `rendot_sprites_sides` for a static SideImage, side sprite, dialogue portrait, or an expression shown beside a line. A side sprite is a separate head-and-shoulders image linked to speech. The word "side" describes its dialogue role. A side-facing full-body character still belongs to Sprites. A portrait driven by an animated Flow actor belongs to that actor's Flow setup.

## How the game selects a portrait

The dialogue screen must display the starter portrait or bind a native Visual to **Side Image**. A standard static ID begins with `side` and the character's image tag. The speaker alias in the script can differ from that tag. Remaining attributes select the artwork. Read the actual saved story, visible actors, layer and incoming branches before assigning an expression.

```renpy
label greeting:
    anna neutral casual "I can hear you."
    anna @ smile "That was close."
    anna "Give me a minute."
    show anna thoughtful1 casual
    anna "I'm here now."
    return
```

With the matching standard portraits and no actor initially visible, the first line requests `side anna neutral casual`. The temporary `@ smile` uses `side anna smile casual` just for that line. The previous expression resumes. The costume can carry forward. Persistent dialogue attributes change remembered appearance. With **Side Image Only Not Showing** enabled, showing the actor suppresses her side portrait. With it disabled, a matching portrait can also accompany a visible actor. The same line may have different roles on different branches.

The runtime resolves the most specific unique matching image. An ambiguous or missing match uses the configured fallback. A custom prefix, actor override, composite or layered image can change the result. The Sides index covers independently addressable static portraits under the standard side family. Trust its IDs. Keep unnumbered tags, existing numbers, modifiers, costume and bindings exactly. Do not invent a pose number or issue `show side ...`. If an expected ID is missing, check saved dialogue, actor visibility, alias, resource, costume and binding. Report an unsupported binding rather than sending it to a stage tool.

## Prepare, generate and verify

1. Confirm the game via `rendot_project_inspect`. Call `rendot_sprites_sides` with `action: list` and optional `character` or `costume`. Follow `next_offset`. Keep `version`, exact `id`, occurrence count, modifiers and existing status. For missing-only work exclude `in_game` and already staged IDs. One ID supplies all its occurrences.
2. Use `context` with `version`, `id` and each zero-based `occurrence`. Read the surrounding events and branch. Reconcile conflicting uses before choosing one face. Use the character and mixed-emotion guidance in [facial acting](mannequins.md#read-mixed-emotions-from-the-scene) without entering Pose Studio.
3. Inspect `preview` with `source: reference`. For an existing portrait compare `source: game`. In **Characters → Portrait or other reference**, a usable source has clear head and hair margins, neck, both shoulders and a plain or transparent background. The Connector checks the silhouette. A validated portrait or cached neutral portrait is used directly. `costume_base` means submission first creates a neutral portrait from that outfit's base and reuses it for the costume, model and resolution. It is an intermediate image. If `reference` is `missing`, identify the missing character and costume in Characters and continue with independent IDs.
4. Page through `emotions` and read the full descriptions. Choose a matching `preset` or write a custom English `emotion` specifying gaze, eyelids, brows and mouth, then a blank line and `Emotion Tags:` with compatible cues. Keep the expression readable at dialogue size. Preserve framing, identity, hair, clothes and shoulders. The whole portrait receives the expression. Omit body pose, standing, rig, camera, face crop, mannequin, detailer and retag instructions. Generation uses the shared Connector model and resolution.
5. Only when saving drafts is requested, call `prepare` with `version` and `items`. This opens **Sides** and saves facial expressions without generation. Read `context` again to check the stored expression. For prompt suggestions only, respond in chat. Never use `rendot_sprites_setup`, `rendot_sprites_pose`, `rendot_sprites_submit` or `rendot_sprites_retag` for these IDs.
6. For requested generation use `submit` with the current `version` and one item per distinct ID. Each item can specify a preset or custom expression directly. To use a reviewed draft supply the ID alone. Submit a single group of side portraits. Keep stage batches separate. Poll `status` with the returned `batch_id`. Check individual statuses and errors. A finished batch may still contain failed images. After interrupted transport inspect status before retrying.
7. For each ready ID, inspect `preview` with `source: result`. Compare identity, transparent cutout, complete hair and shoulders, costume, expression and consistent eye level against the reference and original. Inspect the actual image block. Keep unapproved results in Sides. To accept or discard a reviewed result send `accept` or `discard` with `id` and its latest `review_id`. If stale, preview again.
8. Only for requested publication, use `import` with exact accepted `ids`. Other staged work stays pending. New portraits go under the game's `sprites/sides/<image-tag>/`. A replacement keeps its existing file and fits the full portrait onto the existing canvas. Verify `list`, `preview` with `source: game` and the relevant dialogue, including the following line and visibility transition. The procedure leaves dialogue and stage IDs intact.

### Example calls to rendot_sprites_sides

Substitute values from the current session. Never submit a sample ID blindly.

```json
{"action":"prepare","version":"<version>","items":[{"id":"side anna smile casual","emotion":"She looks back with softened brows, slightly narrowed eyes and a small relieved smile.\n\nEmotion Tags: relieved smile, soft brows, slightly narrowed eyes, closed mouth"}]}
```

```json
{"action":"submit","version":"<version>","items":[{"id":"side anna smile casual"}]}
```
