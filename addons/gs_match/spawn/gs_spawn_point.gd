@tool
class_name GSSpawnPoint
extends Node3D

## One place a player can appear.
##
## A marker with a team, some tags and a cooldown. It does no selection of its own —
## that is [GSSpawnSelector], because choosing between points needs to see all of
## them and the danger around each.

## Which team may use it. Zero means anyone.
@export_range(0, 32, 1) var team: int = 0

## Free-form tags a game mode filters on: `attackers`, `round_start`, `vip`.
@export var tags: Array[StringName] = []

## Off means the point is not offered at all. For a point inside a door that is shut,
## or a zone the round has not opened yet.
@export var enabled: bool = true

## Ticks after use before this point is offered again.
##
## The reason it exists is telefragging: two players spawning on the same point within
## a few ticks appear inside each other. A cooldown of a couple of seconds costs
## nothing on a map with enough points and prevents it entirely.
@export_range(0, 600, 5) var cooldown_ticks: int = 120

## Preference weight. Higher points are chosen first when danger scores are equal.
@export_range(0.0, 10.0, 0.1) var weight: float = 1.0

## Tick this point was last spawned on. -1 when never.
var last_used_tick: int = -1

## Who used it last, for diagnostics.
var last_user: String = ""


static func make(position: Vector3, team_id: int = 0) -> GSSpawnPoint:
	var point := GSSpawnPoint.new()
	point.position = position
	point.team = team_id
	return point


# hot-script: rules runs on an event: once per spawn or round start. Per-tick work here: WRITE IT IN RUST.
func reset() -> void:
	last_used_tick = -1
	last_user = ""


## Where a player actually appears, and facing which way.
##
## The point's own transform, with the scale dropped: a spawn marker scaled in the
## editor for visibility would otherwise scale the player placed on it.
func spawn_transform() -> Transform3D:
	return Transform3D(global_transform.basis.orthonormalized(), global_position)


func describe() -> Dictionary:
	return {
		"node": name,
		"team": team,
		"tags": Array(tags),
		"enabled": enabled,
		"last_used": last_used_tick,
	}


func _to_string() -> String:
	return "GSSpawnPoint(%s, team %d)" % [name, team]
