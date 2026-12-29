# Working on RenDot

Install the [addon](README.md#installation) in an empty Godot 4.8 project. Keep the project, its generated game, and editor caches outside the addon directory.

| Directory | Responsibility |
| --- | --- |
| [editor](editor/) | Workspace, project setup, import, story editing, debugging, and export |
| [language](language/) | Story parsing, compilation, and native syntax |
| [runtime](runtime/) | Playback, state, saves, and embedded sessions |
| [presentation](presentation/) | Stage, dialogue, native controls, and transitions |
| [extensions](extensions/) | Optional integrations and features |
| [templates](templates/) | Starter resources and screens |
| [assets](assets/) | Bundled fonts and fallback artwork |

Keep the folder at `res://addons/rendot/`. The editor entry point is [plugin.gd](editor/plugin.gd), registered in [plugin.cfg](plugin.cfg). To check a clean install, create a blank game, play both choices in the starter, and reopen the project to check the game registration.

See the [migration guide](instruction.md) for manual adaptations after importing a Ren’Py project.
