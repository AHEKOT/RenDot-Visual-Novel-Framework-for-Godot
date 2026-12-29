# Godot Asset Store release

## Build the addon ZIP

From the repository root, package the committed version.

```sh
mkdir -p dist
git archive --format=zip --output=dist/RenDot-0.3.0-alpha.1.zip HEAD
```

[.gitattributes](.gitattributes) limits the ZIP to [addons/rendot/](addons/rendot/). The archive starts at `addons/` and includes the plugin manifest, README, MIT license, third-party notices, and resources. The root README and artwork stay in the repository. No submodule checkout or Git LFS download is needed.

Before each release, match the archive name and listing version to [plugin.cfg](addons/rendot/plugin.cfg). Keep the two licenses identical and update both READMEs. Use **Asset Store → Import** in an empty project to check the archive with the default installation folder. Follow the [first scene](README.md#your-first-scene) through both choices.

## Listing draft

| Field | Value |
| --- | --- |
| Asset name | RenDot |
| Type | Addon |
| Version | 0.3.0-alpha.1 · unstable |
| Minimum Godot version for this release | 4.8 |
| License | MIT · Copyright (c) 2026 MiuProject |
| Suggested tags | visual novel, dialogue, narrative, editor |
| Thumbnail | [1280 × 720 PNG](media/store.png) |
| Screenshot | [RenDot project setup in Godot 4.8](media/workspace.png) |

**Summary**

Write branching stories, design dialogue screens, and play visual novels in the Godot editor.

**Description**

RenDot pairs plain-text story scripts with editable Godot scenes. Write dialogue and choices, follow branches on the Story Board, preview menus, and inspect variables during play. The runtime includes saves, rollback, dialogue history, and persistent progress. You can also embed conversations in an existing game.

After installation, enable RenDot for Godot in Project → Project Settings → Plugins. Open RenDot → Project Settings and select Create Blank Game. Press F5 and choose Start.

The alpha importer converts supported Ren’Py source into native project files. Custom Python and game-specific integrations may need manual adaptation. Some media conversions require FFmpeg and FFprobe. The graphical editor starts a local MCP server for optional client connections.

**Version notes**

This alpha snapshot includes the Godot editor workspace, story compiler, native runtime, starter interface, localization tools, and Ren’Py importer.

## Before submitting

- Review the [store guidelines](https://store.godotengine.org/guidelines/) and [submission instructions](https://docs.godotengine.org/en/4.8/community/asset_store/submitting_to_asset_store.html).
- Choose the publisher and URL slug. Add the source link once the repository is public.
- Complete the [AI usage disclosure](https://docs.godotengine.org/en/4.8/community/asset_store/faq.html) for the version being uploaded. AI assisted with the README, packaging, and promotional layout. Check the provenance of the framework code, artwork, and previews when describing the full scope.
- Upload the ZIP under **Versions**. Add the thumbnail and screenshot separately under **Media**. Check the license, version, and compatibility fields before requesting review.
