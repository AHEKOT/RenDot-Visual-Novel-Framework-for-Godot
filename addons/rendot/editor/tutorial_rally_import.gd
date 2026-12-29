@tool
extends RefCounted
## Explicit substitution for the stock SDK lesson only. Leave the tutorial's
## displayed excerpts intact and never discard a user's modified Python.
const Document = preload("res://addons/rendot/language/source_document.gd")
const SDK_862 := "9dbb253791f930e3f9be0a525fd5e5ebc390f045ba8b55dbd1c29ec6c1f4adbd"
const SCENE := "res://addons/rendot/extensions/rally/rally.tscn"

static func convert(original: String, expanded: String, config, issues: Array) -> String:
	if original.replace("\r\n", "\n").sha256_text() != SDK_862 or config.interaction_scenes.has("rally"): return expanded
	var spans := Document.blocks(expanded)
	if spans.size() != 7 or spans[1].header != "init python:" or spans[2].header != "screen pong():" or spans[5].header != "label play_pong:": return expanded
	var lines := expanded.split("\n")
	var call := lines.find("    call screen pong")
	if call < 0 or not ResourceLoader.exists(SCENE, "PackedScene"): return expanded
	var scene := load(SCENE) as PackedScene
	if scene == null: return expanded
	for i in range(spans[1].line - 1, spans[3].line - 1): lines[i] = ""
	lines[call] = '    invoke story.interact("rally", {"opponent": "Eileen", "opponent_id": "eileen"})'
	config.interaction_scenes["rally"] = scene
	issues.append({"file":"indepth_minigame.rpy", "line":236, "severity":"warning", "code":"tutorial-rally",
		"message":"The SDK minigame uses the native Orbit Rally example. The lesson still displays the original Python excerpt."})
	return "\n".join(lines)
