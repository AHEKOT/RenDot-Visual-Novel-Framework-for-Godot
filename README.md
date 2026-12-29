![RenDot — Visual Novel Framework for Godot](media/banner.png)

<p align="center">
  <strong>Godot 4.8</strong> &nbsp; · &nbsp; <a href="addons/rendot/plugin.cfg">v0.3.0-alpha.1</a> &nbsp; · &nbsp; <a href="LICENSE">MIT</a>
</p>
<p align="center">
  <a href="https://rendot.citrussun65536.chatgpt.site/">Play the demo</a> &nbsp; · &nbsp;
  <a href="https://rendot.citrussun65536.chatgpt.site/docs/">Interactive documentation</a> &nbsp; · &nbsp;
  <a href="#installation">Installation</a> &nbsp; · &nbsp;
  <a href="#your-first-scene">Your first scene</a> &nbsp; · &nbsp;
  <a href="#inside-the-editor">Inside the editor</a> &nbsp; · &nbsp;
  <a href="#renpy-import">Ren’Py import</a> &nbsp; · &nbsp;
  <a href="#license">License</a>
</p>

**RenDot** is a visual novel framework for Godot. Write dialogue and choices in the familiar style of Ren’Py using plain-text `.rds` files. Build the world around your story with Godot’s scenes, cameras, animations, and visual editor.

When a character shouts **“Run!”**, you can hand control to the player. Build the chase as a [Godot minigame](https://rendot.citrussun65536.chatgpt.site/docs/#godot/interactions), pass the outcome back to the script, and let the next conversation depend on who got away.

Use RenDot for a complete visual novel or [embed a conversation in an existing game](https://rendot.citrussun65536.chatgpt.site/docs/#godot/session). RenDot handles saves, rollback, dialogue history, and persistent progress.

## Installation

Open a project in **Godot 4.8**. For your first visual novel, start with an empty project. [See the installation guide](https://rendot.citrussun65536.chatgpt.site/docs/#start/install).

1. In the editor, choose **Asset Store → Import** and select the RenDot ZIP.
2. Leave the installation folder at `res://`. Check that the preview shows `addons/rendot/`, then click **Install**.
3. Once the import finishes, open **Project → Project Settings → Plugins** and enable **RenDot for Godot**. The **RenDot** tab appears at the top of the editor.

**Installing from source?** Copy the entire [`addons/rendot/`](addons/rendot/) folder into your project, then follow step 3. Keep the directory name and path intact.

The starter runs in standard Godot without Python, the Ren’Py SDK, or external services. RenDot configures the input actions for you.

## Your first scene

Try [writing a line](https://rendot.citrussun65536.chatgpt.site/docs/#start/first) and [adding a choice](https://rendot.citrussun65536.chatgpt.site/docs/#start/first-story) in your browser, or follow the steps below in Godot.

In **RenDot → Project Settings**, click **Create Blank Game…**, enter a title, and click **Create**. Press **F5**, then choose **Start** to try the short story that ships with the template.

Open `res://game/scripts/story/start.rds` from the FileSystem dock. Replace its contents with this scene, save, and play again.

```renpy
label start:
    scene black
    "Someone knocks from inside the book."
    guide "Should we let them out?"
    menu:
        "Open the cover":
            "A tiny dragon steps onto the desk."
        "Knock back":
            "A pencil slips out. A note follows."
            guide "It says, 'Use the door on page nine.'"
    return
```

The starter already defines `guide`. A line without a speaker goes to the narrator. Each choice runs its indented lines, and both paths reach `return`, which takes you back to the main menu.

> **Try it** &nbsp; Change the Guide’s display name in `game/characters.tres`. Play either route again. The nameplate changes while the script keeps using the same `guide` alias.

## Inside the editor

![RenDot in Godot 4.8 showing project settings, the blank game and import actions, and the workspace sidebar](media/workspace.png)

| In the interactive handbook | What you can do in Godot |
| --- | --- |
| [Script editor](https://rendot.citrussun65536.chatgpt.site/docs/#editor/script) | Open an `.rds` file in **Script**. Use completion and the **Script Elements** dock to write dialogue and choices. |
| [Live Script](https://rendot.citrussun65536.chatgpt.site/docs/#release/live) | Edit the line on screen while playing and see how the new wording fits the scene. |
| [Story Board](https://rendot.citrussun65536.chatgpt.site/docs/#editor/board) | Follow choices between labels, inspect conditions, and see where branches meet. |
| [3D scenes](https://rendot.citrussun65536.chatgpt.site/docs/#world/scene) | Place cameras on a set, cut to a close-up, and cue an animation from the story script. |
| [Minigames](https://rendot.citrussun65536.chatgpt.site/docs/#godot/rally) | See how Orbit Rally returns the winner to the script so the story can branch on the result. |
| [Dialogue UI](https://rendot.citrussun65536.chatgpt.site/docs/#gui/dialogue) | Arrange the dialogue box in `game/gui/game_ui.tscn` with Godot’s 2D editor. |
| [Menus and themes](https://rendot.citrussun65536.chatgpt.site/docs/#gui/menus) | Edit `game/gui/menus.tscn` and `game/gui/theme.tres`, then try the screens in **GUI Preview**. |
| [Screen filters](https://rendot.citrussun65536.chatgpt.site/docs/#effects/stack) | Combine effects or turn the background black and white while keeping the cast in color. |
| [Debug Data](https://rendot.citrussun65536.chatgpt.site/docs/#editor/debug) | Set a breakpoint and inspect the variables that determine which choices appear. |
| [Localization](https://rendot.citrussun65536.chatgpt.site/docs/#language/review) | Review each line in context and store approved translations in Godot resources. |
| [AI agents](https://rendot.citrussun65536.chatgpt.site/docs/#tools/script) | Connect an MCP client to preview script changes or [draft translations across story branches](https://rendot.citrussun65536.chatgpt.site/docs/#language/agent). |
| [VNCCS Connector](https://rendot.citrussun65536.chatgpt.site/docs/#art/connector) | Connect a generation provider to create sprites and backgrounds, then [stage a scene](https://rendot.citrussun65536.chatgpt.site/docs/#art/stage) in Godot. |

Godot’s **Play** and **Export** commands compile the registered story.

<details>
<summary><strong>How does RenDot fit into an existing game?</strong></summary>

Creating or importing a game writes `res://game/`, selects its main scene, and sets the project viewport. Use one registered story project per Godot project. Keep your existing project under version control before running setup.

For a conversation inside a larger game, use [RenDotStorySession](addons/rendot/runtime/story_session.gd) with an embedded story player. The host can pass arguments to a label, wait for a result, and choose which nodes to pause, hide, or temporarily block from receiving input. The host owns world state and its restoration.

</details>

<details>
<summary><strong>Which tools need external software?</strong></summary>

Media conversion may need FFmpeg and FFprobe. Some VNCCS art workflows use a separate generation service or Blender. None of these tools is required to play the starter.

In the graphical editor, RenDot starts a local MCP server on `127.0.0.1`. To connect a client, open **Project → Tools → RenDot MCP Connection**. Keep the connection token private and exclude `.godot/` from version control.

</details>

## Ren’Py import

Follow the [Ren’Py import guide](https://rendot.citrussun65536.chatgpt.site/docs/#import/run) in a fresh Godot project. Choose **Import Ren’Py Project…** and select the original project or its `game` directory. Keep the source outside your Godot project. RenDot converts supported content into editable story files, scenes, resources, and media.

This is an **alpha** importer. RenDot does not execute Python from the source game. Custom Python, shaders, extensions, and complex screens may need manual adaptation. Start with the [import report](https://rendot.citrussun65536.chatgpt.site/docs/#import/report) at `game/build/import-report.json`, then check `game/build/report.json` as you adapt the game.

[What carries over?](https://rendot.citrussun65536.chatgpt.site/docs/#import/scope) · [Manual migration guide](addons/rendot/instruction.md)

## License

[MIT](LICENSE) © 2026 MiuProject. Bundled fonts, extension components, and third-party assets retain their [respective notices](addons/rendot/THIRD_PARTY.md).
