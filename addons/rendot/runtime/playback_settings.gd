@tool
class_name RenDotPlaybackSettings
extends Resource
## Game defaults. Each player can change playback preferences in their own profile.
@export_group("Fonts")
## Bundled Font resource. An empty value uses the copy of DejaVu Sans shipped with RenDot.
@export var default_font: Font:
	set(value):
		default_font = value
		emit_changed()
@export_group("Language")
## Locale of the original script, such as en, fr or pt_BR.
@export var source_locale := ""
## Fallback translation key when neither the system language nor English is available.
@export var default_language := ""
@export_group("Audio")
@export_range(0, 1, 0.01) var music_volume := 1.0
@export_range(0, 1, 0.01) var sound_volume := 1.0
@export_range(0, 1, 0.01) var voice_volume := 1.0
@export var show_music_controls := true
@export var show_sound_controls := true
## Enables dialogue voice playback and the voice controls in imported screens.
@export var voice_enabled := true
@export_group("Reading")
@export_range(0, 200, 1, "suffix:chars/s") var text_speed := 0.0
@export_range(0, 30, 0.1, "suffix:s") var auto_time := 15.0
## Characters per auto-forward period, plus a fixed allowance on each passage.
@export_range(0.01, 10000, 0.01, "or_greater") var afm_characters := 250.0
@export_range(0, 10000, 0.01, "or_greater") var afm_bonus := 25.0
@export var auto_forward_enabled := false
@export var auto_forward_after_click := true
@export var allow_skipping := true
## Enable the fast-skip shortcut. Explicit Skip(fast=True) actions work independently.
@export var fast_skipping := false
@export_range(0, 1000, 1, "or_greater", "suffix:ms") var skip_delay := 50.0
@export var skip_unseen := false
@export var skip_after_choices := false
## Demo playback only. Zero leaves menu selection to the player.
@export_range(0, 120, 0.01, "or_greater", "suffix:s") var auto_choice_delay := 0.0
@export var wait_for_voice := true
@export var sustain_voice := false
## Number of history entries to keep. -1 keeps the entire history.
@export_range(-1, 100000, 1, "or_greater") var history_entries := 250
## Maximum lines on an NVL page. Zero leaves the page unlimited.
@export_range(-1, 100000, 1, "or_greater") var nvl_page_lines := 0
@export_enum("auto", "show", "hide") var dialogue_window := "auto"
@export_group("Saves")
@export_range(0, 1000) var autosave_slots := 10
@export_range(0, 1000) var quicksave_slots := 10

@export_group("About")
@export_multiline var about_description := ""
@export var about_team_heading := ""
@export var about_team: PackedStringArray = []

@export_group("Menu Transitions")
const Transition = preload("res://addons/rendot/runtime/interface_transition.gd")
const MENU_EFFECTS := {"enter_transition": "enter_menu", "exit_transition": "leave_menu", "intra_transition": "change_menu", "after_load_transition": "after_load", "end_game_transition": "end_game", "end_splash_transition": "end_splash"}
@export var enter_menu: Transition
@export var leave_menu: Transition
@export var change_menu: Transition
@export var after_load: Transition
@export var end_game: Transition
@export var end_splash: Transition

## Preserve the order of literal imported settings relative to scripted initializers.
@export_storage var initialization_order := {}


func game_font() -> Font:
	if default_font != null: return default_font
	var path := "res://addons/rendot/assets/fonts/DejaVuSans.ttf"
	return load(path) as Font if ResourceLoader.exists(path, "FontFile") else null
