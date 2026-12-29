@tool
extends "res://addons/rendot/runtime/asset_alias.gd"
## Aliases belong to the registered scene. Values are relative Camera3D paths.
@export var cameras: Dictionary[String, String] = {}
## Optional per-alias overrides for scene-specific variants.
@export_storage var variants: Dictionary = {}
