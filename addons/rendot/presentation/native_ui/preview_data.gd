@tool
extends Resource
## Editor-only sample inputs. Runtime never merges these into story state.
@export var canvas_size := Vector2i(1280, 720)
@export var context: Dictionary = {}
@export var adjustments: Dictionary = {"next_id": 1, "models": {}}
@export var assets: Dictionary = {}
@export var images: Dictionary = {}
@export var variants: PackedStringArray = ["pc", "large"]
@export var service_values: Dictionary = {}
@export var notes: PackedStringArray = []
