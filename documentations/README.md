# Maintaining the RenDot handbook

This directory contains the standalone source for the interactive handbook. See [RenDot Site](site/README.md) for the local site build, independent documentation version, and GitHub Actions deployment to Azure.

## When RenDot changes

1. Check the affected behavior in [the framework](../addons/rendot/). Follow a change from the public entry point through registration, parsing, execution and presentation as applicable. Check the current starter project, defaults and actual Inspector labels. For an import change inspect both conversion and the resulting native project.
2. Update the relevant [lessons](lessons/), usage examples, [reference data](reference/), search terms, links and migration instructions in the same change. Follow callers, aliases and renamed or removed parameters across chapters. Keep [native default arguments](reference/native-defaults.txt) aligned with their parameter lists. Check [index generation](tools/indexes.py) and [contract extraction](tools/contracts.py) when the exposed API changes. Edit source files. Rebuild the generated `dist/` locally.
3. Document the purpose, prerequisites, syntax, return value, side effects, state lifetime and limits of every affected operation. Explain every argument and setting, including type, required or optional status, default, units, allowed values, combinations and failure cases where relevant. Check native services, GDScript methods and signals, resources, Inspector fields and editor tools as well as story syntax. Describe changes in observable behavior even when signatures stay the same.
4. For a fix that restores existing behavior, verify the published steps and examples. Correct every discrepancy. If existing guidance already matches the restored behavior, leave it intact. Keep implementation history, task lists, test logs and game-specific notes outside the reader.

## Native authoring and migration

- Start new projects with the current native workflow. Teach Godot scenes, Controls, themes, resources, signals, GDScript and the supported RenDot story commands. For example, show a registered Godot module and its Button connection when explaining a screen call. A construct accepted by the importer alone belongs in [Migration](lessons/29-import.json).
- Compare the entire relevant section of the matching Ren’Py SDK manual, including prose, defaults, parameters, callbacks and exceptions. For each legacy operation, explain what import creates, what is preserved, what needs manual work and how to reproduce the result with native tools. Link to the precise native lesson. State unsupported cases plainly. Never present a source signature as proof of native support or link readers to Ren’Py documentation.
- Keep [migration guidance](reference/guidance.txt) specific to the operation and its owning widget. Check search results and both ends of each cross-reference after reordering examples. An index match alone does not verify the explanation or execution.

## Examples that teach

- Preserve the reader’s visual style. Organize each page around a clear task. Explain setup, the smallest useful code or editor steps, the expected result and why it happens. Group related operations when useful. Let readers see the example without working through unrelated choices. Dot speaks like a child in short, simple English.
- Use a live example when a code edit or an action makes a meaningful difference in the game. Use the real behavior in the [Godot preview](tutorial/) and [reader](web/). A renamed heading, a parameter picker or a status string alone is insufficient. For an operation without a meaningful preview, use a worked example with concrete inputs, outcome and verification steps.
- Give each demonstration independent state. Within each page vary the situation, Dot’s pose, background and any relevant props. Use sound or music only to teach an audible behavior, with distinct clips and deliberate playback. Keep other examples silent. Preserve useful existing examples when moving material.
- Check every changed example in isolation and beside its neighbors. Change the code, try branches and disabled states, replay and reset in both orders. Look at the rendered scenes on desktop and a narrow screen. Check framing, gaze, scale, occlusion, legibility, input targets, keyboard focus and audio isolation as applicable.

## Verification

Run from `documentations/`. Use the Godot version in [tutorial/project.godot](tutorial/project.godot) and its matching `web_nothreads_release.zip`. Install the locked reader dependencies with `npm ci` if missing.

- For prose, links and reference edits, run `npm run build` and `python3 checks/parity.py`. For SDK comparisons pass the extracted documentation directories containing `objects.inv` and HTML, for example `python3 checks/parity.py "$SDK_863_DOC" "$SDK_853_DOC"`. Review changed signatures and actual behavior separately.
- Rebuild the Web preview when runnable code, scene identifiers, assets, tutorial logic or framework dependencies change. Run `python3 tools/pack.py "$WEB_TEMPLATE" --godot "$GODOT" --probe` with the ZIP and executable paths. This assembles the book, probes configurations in an isolated muted Godot project and exports the preview. A plain book build cannot refresh the packaged scenes.
- Use `npm run serve` if the local reader is not already running. Open the changed route at [the local reader](http://127.0.0.1:8147/) and exercise it. For changes to shared reader or runtime behavior run `npm run check` against the served build with Chrome installed. After a passing full check, use focused checks for isolated edits. Resolve failures before continuing and keep existing expectations intact.
