# RenDot migration instructions

Use this guide when manually adapting a Ren’Py import or updating an imported game to the current RenDot and Godot contracts. Apply Ren’Py compatibility at the import boundary. Use current RenDot syntax and Godot APIs in the resulting game.

## Diagnose, adapt, and rebuild

1. Open `build/import-report.json` and locate the input line in the original Ren’Py project.
2. Identify the behavior to preserve and the native owner of its state. Implement reusable work in the addon and game mechanics in native game scripts or scenes.
3. Treat `build/report.json` as the current compiler result. Replace unresolved `migration.pending` calls and register scenes or native services where required.
4. Build and verify the affected routes with an isolated profile. Compare the original when fidelity matters.

## 1. Source, expressions, and story flow

**Recognize.** Syntax or expression diagnostics, missing labels, unsupported expression operators, unresolved store namespaces, compiled-only source and archived modules.

**Migrate.** Recover editable `.rpy` source for behavior found only in `.rpyc` or an archive. Use the original input paths to locate unsupported declarations. Use native RenDot statements for branching, labels, menus and values. Keep local-label scope and `call`/return behavior intact. Convert Python assignments and read-modify-write statements to supported `set` operations when their evaluation order and state changes match. Replace arbitrary named-store objects with explicit serialized story data, Godot resources or controller state according to their lifetime.

**Verify.** Exercise the original route with the same inputs. Check conditional branches, returns, updated values and any translations or voice IDs affected by the edit.

## 2. Python functions, classes, and modules

**Recognize.** `python-call`, `custom-python`, `source-api`, `external-source`, missing adapters, or dynamic functions and objects stored by the source.

**Migrate.**

- Map supported Ren’Py operations to their current built-in RenDot services. For a game-specific direct call, attach typed GDScript methods to a Godot node and register them in **Story Methods** on `GameConfig` with a qualified name, target script, node path, method and mode.
- When the native controller belongs in a reusable scene, inherit `story_method_host.gd` on its root, publish the methods there, and assign the scene under **Story Method Scenes**. Make each target path relative to the scene root. Verify the same calls on a live scene instance after Build.
- Use **Query** for a side-effect-free calculation that can appear in an expression. Use a live `invoke namespace.command(...)` for a **Command** and `-> result` if the caller needs a return value. Transfer serializable story values across the boundary. Use plain arrays and dictionaries in method signatures. Use **Renpy Name** only to map the original direct call during conversion. Write the registered name in active RenDot and native controllers.
- Replace Python callbacks, callable factories such as `renpy.curry`, and custom actions with explicit GDScript methods, bound callables, or Godot signals at the owning node. Replace external Python modules with Godot-side logic or an explicitly configured provider. Trace initialization, cleanup, error handling and all call sites before marking the source adapted.
- Use `NativeExtension` for the framework hooks it already exposes, such as displayables, transform sampling and text effects. Keep input or minigame waits in a resumable story interaction.

**Verify.** Check the registered name, argument and return contracts, calling contexts and observable effects. Check visual bindings if screens also called the function. Confirm source conversion emits the current call name and Build accepts it.

## 3. Initialization, configuration, and startup

**Recognize.** `init python`, `init offset`, initializer diagnostics, `config.*` assignments, startup callbacks, or a generated `initialize N:` block with live consumers.

**Migrate.** Trace what each block produces and when the original first reads it. Move literal engine configuration to Godot project settings or `GameConfig`, static presentation to scenes and themes, and service setup to its owning Godot node. Put literal new-game and profile defaults in the state resource. Keep expressions that depend on initialization order in native initializers. When priority and source order affect the result, preserve that order in declarative data or explicitly sequenced native setup. Remove empty or obsolete fragments after checking their consumers. A generated `initialize` block may still populate a style, gallery or configuration value used by a native screen. Move the value and update its readers before removing that block.

Startup story labels belong in the intro scenario. Preserve the distinction between the once-per-launch splash and menu-entry hooks. Put engine-loading and platform splash artwork in Godot’s boot and export settings.

**Verify.** Check first launch, return to the title, a second new game and a profile with existing data. Check that dependent screens see the same configuration at first use.

## 4. Saves, persistent state, rollback, and waiting

**Recognize.** Assignments to `persistent`, mutable store objects, callbacks around save/load, a Python block that waits for interaction, or effects that repeat after restore.

**Migrate.** Use ordinary story variables for rewindable state, `persistent` for durable profile values and screen locals for view state when appropriate. Keep nodes, resources and callables in Godot. Store serializable data and stable IDs in story snapshots. Use `GameConfig.interaction_scenes` and `invoke story.interact(...)` for custom waits. Capture the scene’s resumable state and version, and complete or cancel through the interaction contract. For an external or irreversible effect, define an idempotent operation or an explicit rollback boundary. Treat save-format compatibility separately from source conversion. Preserve existing files and surface incompatible saves through validation.

**Verify.** Test fresh and existing profiles, save/load while the interaction is open, rollback across the affected statement, and return to the story after completion or cancellation. Check that external work is not replayed on restore.

## 5. Native screens, input, and layout

**Recognize.** Screen registration and GUI conversion diagnostics, custom `Action` or `InputValue` classes, missing bindings, unsupported layouts, or differences between preview and Play.

**Migrate.** Build an editable Godot `.tscn` with native Controls, themes and an authored controller. Preserve screen parameters, modal behavior, default focus, input submission and cancellation, navigation, and the result returned to the calling label. Add complete NativeScreen modules to a registered GUI scene’s **Modules** dictionary and bind system routes in `GameConfig`. Edit the published scene and controller together when their binding or node contracts change. Use explicit sample inputs for editor preview. Keep gameplay calls, external services and writes outside preview. For a custom input action, wire native input signals and update the actual bound value or story result.

**Verify.** Open the screen along its real route and test keyboard, pointer or touch paths relevant to the feature. Check condition changes, repeated entries, screen return values, reopening and viewport sizes that affect layout.

### Replace a game-owned WebView menu

**Recognize.** A source `screen` opens a local WebView, sends a context payload
and dispatches commands from browser callbacks. The importer cannot infer the
routes and controls defined in the local HTML and JavaScript, or their native
state owners. A fallback title may build successfully while omitting the
story actions behind the WebView.

1. Trace the source screen's entry condition, the view's command and preference
   callbacks, and its content IDs. Identify the persistent fields that select
   each route and the behavior when the player returns or restarts.
2. Add a native Control scene at the same route and bind actions alongside its
   existing screen controller. If the variant replaces the title and several
   menu pages, add a GUI scene with the replacement modules. Register it in
   **GUI Menu Scenes** and use **GUI Menu Selection** to return its key from
   the existing persistent flag. Keep shared route names and parameters in
   both scenes. Position controls inside the original display rectangle when the menu is
   part of stage artwork. Bind interactive regions and keep the foreground
   art non-interactive.
3. Route actions through the game registration and existing native screens.
   Stage any new-game variables before `Start`. Keep progress and archive
   permissions in their existing profile dictionaries, and map document IDs to
   the registered viewer. Apply preference changes through the live player.
   Route confirmation through the player so it survives a screen refresh.
4. Build and start with a muted isolated profile. Earn the menu handoff through
   gameplay, then test each route at the progress state that unlocks it. Check
   an earned and a locked archive entry, apply and reset a preference, and
   verify that cancellation keeps the player at the title. Relaunch with the
   saved progress and verify the same next action is available.

## 6. Text, styles, localization, and custom displayables

**Recognize.** Python text-tag registration, custom `Displayable` subclasses, shader/render callbacks, unsupported text formatting, missing style bindings or font and locale issues.

**Migrate.** Move static style values to Godot themes and scene properties. Keep dynamic text conditions and style precedence in native bindings. Use `RichTextEffect` and the existing text-effect hooks for animated tags, and a native Control or shader where behavior belongs to a displayable. Preserve tag arguments, nesting, visible text and reading behavior. Keep original dialogue and translations in their catalogs and preserve identifiers used for voice or translation lookup.

**Verify.** Compare the affected dialogue and UI in context. Exercise normal and translated text, reflow, tag boundaries, and any changed skip, auto-read or accessibility behavior.

### Adapt Kinetic Text Tags

When an imported game registers Kinetic Text Tags in Python, assign a
**Text Decorators** resource in its `GameConfig`. Build and open a scene
with each tag the game uses. The extension resolves the legacy tags in
native text at runtime. New authoring can use a `decorate` clause or
named inline parameters. If rewriting a dialogue line with a voice or
translation key, preserve its previous identifier with `id`. Use
`RichTextLabel` for decorated GUI text and check translated text and
line breaks in the actual scene.

## 7. Stage, transforms, and animation

**Recognize.** Missing image or transform names, unsupported ATL events, custom transitions, displayable composition or actor layering differences.

**Migrate.** Resolve the named image through the category catalog or register the actor scene and use current stage services for programmatic operations. Rebuild unsupported motion with native animation clips, scene transforms, shaders or signals. Preserve layer and tag identity, draw order, anchors and offsets, timing, repeat behavior, and the point at which control returns to the story. For simple effects such as shake, choose an authored animation when it reproduces the intended motion and blocking policy.

**Verify.** Compare position, draw order and animation timing in the actual scenario. Exercise hide/show, replacement and save/load during motion if relevant.

### Preserve built-in transition boundaries

1. Keep `with None`, inline `with`, and bare `window show` / `window hide` in the imported scenario. Preserve an explicit window `None` and the declared default window transitions. Build the native project again after upgrading the compiler so the compiled instructions retain these distinctions.
2. If an import reports a Dissolve mipmap or time curve, inspect the original transition declaration. Use the plain duration when it matches the intended effect or replace the custom effect with a native animation or shader that preserves the required sampling and timing.
3. Compare the first frame and midpoint of the effect. Check that an outgoing actor stays in front of its background, a targeted background transition leaves the foreground visible, and `with None` supplies the next transition's starting scene. Open and close a menu during a blocking transition and check for the next line.

### Group computed backgrounds in a stage scene

Recognize repeated `scene expression` calls that select among rendered
variants of the same location. The importer preserves the expression and
its identifiers because the available variants depend on the game's native
adapter.

1. Record the existing result identifier and artwork for each input combination.
2. Create a PackedScene for each native variant, or share one scene whose root
   implements `apply_stage_image(image)` to select the artwork by identifier.
3. Register the matching scene under each existing identifier in **Stage Scenes**.
   Keep the existing selection call and IDs so old stage snapshots still
   resolve their saved artwork.
4. Build and launch an affected label. Check the variant selection, a
   state change and restoration of a save made with a different variant.

## 8. Assets, audio, and video

**Recognize.** `asset-alias`, case collisions, missing images, unsupported media or decode, playback and voice issues.

**Migrate.** Trace the original alias to its authored destination and actual file. Resolve case conflicts explicitly and preserve active aliases. When moving an imported asset, update the corresponding Godot resource in `aliases/` and rebuild. Keep media masters in the original input project. For unsupported codecs, configure the authoring media preparation tool and produce a supported runtime copy. Preserve practical equivalence in duration, loop points, channels, fades and automatic voice lookup. Configure channels and sound buses through the game registration or native project settings.

**Verify.** Resolve aliases through the runtime asset index on the target platform. Play the affected media and check its sync, loop/stop behavior, appearance or poster, and continuation after playback where applicable.

## 9. Platform integrations, optional providers, and export

**Recognize.** `native-service`, `export-policy`, source build rules, platform-specific helpers or an integration with no available backend.

**Migrate.** Use Godot export presets and native platform configuration for supported packaging and launch settings. Implement game-specific integrations behind an explicit provider, with defined lifecycle, cancellation and failure behavior. Keep optional controls visibly unavailable while their provider is missing. Resolve placeholders and warnings according to the feature the target build actually requires.

**Verify.** Export and exercise the affected feature on its target platform when available. Check both provider-present and provider-absent behavior. Record whether the proof covers a fixture, desktop runtime or an actual target device.

## Keep this guide current

During manual work on an imported game, update the relevant class here in the same change when you discover a reusable migration, verify a better method, or change the current contract. Add a new class for a distinct incompatibility. Record the original symptom, the native replacement, why it preserves the required behavior, and the focused check that proved it. Replace obsolete advice as the framework evolves.
