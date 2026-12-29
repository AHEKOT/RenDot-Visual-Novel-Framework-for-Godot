![RenDot — Visual Novel Framework for Godot](media/banner.png)

<p align="center">
  <strong>Godot 4.8</strong> &nbsp; · &nbsp; <a href="addons/rendot/plugin.cfg">v0.3.0-alpha.1</a> &nbsp; · &nbsp; <a href="LICENSE">MIT</a>
</p>
<p align="center">
  <a href="#installation">Installation</a> &nbsp; · &nbsp;
  <a href="#your-first-scene">Your first scene</a> &nbsp; · &nbsp;
  <a href="#inside-the-editor">Inside the editor</a> &nbsp; · &nbsp;
  <a href="#renpy-import">Ren’Py import</a> &nbsp; · &nbsp;
  <a href="#license">License</a>
</p>

**RenDot** brings branching stories into the Godot editor. Write dialogue and choices in plain-text `.rds` files, design your menus in the 2D editor, and press **F5** to play. Build a whole visual novel or let a character in your existing game take over the conversation for a scene.

## Installation

Open a project in **Godot 4.8**. For your first visual novel, start with an empty project.

1. In the editor, choose **Asset Store → Import** and select the RenDot ZIP.
2. Leave the installation folder at `res://`. Check that the preview shows `addons/rendot/`, then click **Install**.
3. Once the import finishes, open **Project → Project Settings → Plugins** and enable **RenDot for Godot**. The **RenDot** tab appears at the top of the editor.

**Installing from source?** Copy the entire [`addons/rendot/`](addons/rendot/) folder into your project, then follow step 3. Keep the directory name and path intact.

The starter runs in standard Godot without Python, the Ren’Py SDK, or external services. RenDot configures the input actions for you.

## Your first scene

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

| What you want to do | Where to start |
| --- | --- |
| Write a scene | Open an `.rds` file in **Script**. Use completion and the **Script Elements** dock as you write. |
| Trace a route | Open **Story Board** to follow jumps between labels and inspect the conditions on a path. |
| Change the dialogue box | Edit `game/gui/game_ui.tscn` in **2D** and inspect the result in **GUI Preview**. |
| Design the title and save screens | Open `game/gui/menus.tscn`. Adjust Godot Controls and the shared `game/gui/theme.tres`. |
| Localize a chapter | Review lines in context in **Localization** and store translations in Godot resources. |
| Debug a choice | Set a breakpoint in the story and inspect variables in **Debug Data** during play. |

RenDot handles saves, rollback, dialogue history, and persistent progress. Godot’s **Play** and **Export** commands compile the registered story.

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

Choose **Import Ren’Py Project…** in a fresh project and select the original project or its `game` directory. Keep the source outside your Godot project. RenDot converts supported content into editable story files, scenes, resources, and media.

This is an **alpha** importer. RenDot does not execute Python from the source game. Custom Python, screens, and platform integrations can require manual work. Start with `game/build/import-report.json`, then check `game/build/report.json` as you adapt the game.

[Read the migration guide →](addons/rendot/instruction.md)

## License

[MIT](LICENSE) © 2026 MiuProject. Bundled fonts, extension components, and third-party assets retain their [respective notices](addons/rendot/THIRD_PARTY.md).
