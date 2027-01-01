class_name GSSpawnSelector
extends RefCounted

## Picks where a player appears.
##
## The default rule is the one almost every arena shooter uses: **furthest from the
## nearest threat, among the points that are available.** A game that wants something
## else replaces [member danger_fn] or the whole selector.
##
## [b]The tie-break is on the node name, not on iteration order.[/b] Two symmetric
## points on a symmetric map score identically, which on a mirrored arena is most of
## them, and leaving the choice to iteration order makes the spawn depend on the order
## nodes happened to be added — different on a server that built the level from a
## scene and a client that built it from a stream.
##
## [b]On the name's text:[/b] `Node.name` is a StringName, and Godot compares two of
## those by where they were interned, so `a.name < b.name` is the same trap again.

## `func(point: GSSpawnPoint) -> float`. How dangerous a point is; higher is worse.
##
## Left unset, [member threats] is used with a simple nearest-distance rule. Replace it
## to weigh line of sight, recent deaths, or a game mode's own idea of danger.
var danger_fn: Callable = Callable()

## Positions to stay away from. The host refills this before each selection.
##
## Enemies only, and it is the host's job to filter: a selector that spawned people
## away from their own team would scatter a squad across the map.
var threats: Array[Vector3] = []

## Below this many metres a point counts as occupied and is skipped entirely, not
## merely scored badly. Spawning here is a telefrag.
var blocked_radius: float = 1.5

## `func(point: GSSpawnPoint) -> bool`. Extra filter, for a game mode's own rules.
var filter_fn: Callable = Callable()

var _selections: int = 0
var _fallbacks: int = 0


## Chooses a point, or null when there is none at all.
##
## [param for_team] filters by team; 0 accepts any point. [param tag] additionally
## requires it, for a round-start spawn or an attacker spawn.
# hot-script: hook the native spawn pick does this itself; the script is for a game that overrides it or for reports. Per-tick work here: WRITE IT IN RUST.
func choose(
	points: Array[GSSpawnPoint],
	tick: int,
	for_team: int = 0,
	tag: StringName = &""
) -> GSSpawnPoint:
	return GSSimMatchTick.select_spawn(self, points, tick, for_team, tag)


func describe() -> Dictionary:
	return {
		"selections": _selections,
		"fallbacks": _fallbacks,
		"threats": threats.size(),
		"custom_danger": danger_fn.is_valid(),
	}
