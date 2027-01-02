extends Node

## Shared counters, assertions and fixtures for the GameSpice Match self-test. Split out of match_selftest.gd for file size.

const TICK_RATE := 60

var _passed := 0
var _failed := 0
var _failures := PackedStringArray()
var _entered := 0
var _completed := 0


# Assertions

func _section(title: String) -> void:
	_entered += 1
	_group(title)


## A section reached its last line. See [constant SECTIONS].
func _done() -> void:
	_completed += 1


func _check(condition: bool, what: String, detail: String = "") -> bool:
	if condition:
		_passed += 1
		print("  ok    %s" % what)
	else:
		_failed += 1
		_failures.append(what if detail == "" else "%s — %s" % [what, detail])
		print("  FAIL  %s%s" % [what, "" if detail == "" else " — " + detail])
	return condition


func _close(a: float, b: float, what: String, epsilon: float = 0.01) -> bool:
	return _check(absf(a - b) <= epsilon, what, "%.3f vs %.3f" % [a, b])


func _group(title: String) -> void:
	print("")
	print("%s" % title)


# Fixtures

func _make_match(rules: GSMatchRules, with_teams: bool = false) -> GSMatch:
	var node := GSMatch.new()
	node.register_service = false
	node.rules = rules
	node.config = GSMatchConfig.new()
	node.config.tick_rate = TICK_RATE
	node.config.auto_start = false
	node.config.log_transitions = false
	node.config.idle_seconds = 0.0

	if with_teams:
		var manager := GSTeamManager.new()
		manager.teams = GSTeam.standard_pair()
		node.teams = manager
		node.add_child(manager)

	add_child(node)
	return node


func _quick_rules(limit: int = 3) -> GSMatchRules:
	var rules := GSMatchRules.deathmatch(limit)
	rules.warmup_sec = 1.0
	rules.countdown_sec = 0.5
	rules.time_limit_sec = 10.0
	rules.min_players = 2
	rules.respawn_delay_sec = 0.5
	rules.intermission_sec = 1.0
	rules.match_end_sec = 1.0
	return rules


## Runs the match forward, one tick at a time, from [param from] for [param ticks].
func _advance(node: GSMatch, from: int, ticks: int) -> int:
	for offset in range(ticks):
		node.tick(from + offset)
	return from + ticks


func _make_spawns(count: int, spacing: float = 10.0) -> Array[GSSpawnPoint]:
	var out: Array[GSSpawnPoint] = []

	for index in range(count):
		var point := GSSpawnPoint.make(Vector3(float(index) * spacing, 0.0, 0.0))
		point.name = "Spawn%02d" % index
		point.cooldown_ticks = 60
		add_child(point)
		out.append(point)

	return out


func _free_spawns(points: Array[GSSpawnPoint]) -> void:
	for point in points:
		point.queue_free()
		remove_child(point)


# Idle.

## The idle look runs once a second: a silent player is told once per idle period, within a second of the
## threshold, and one who keeps acting never is.
func _test_player_idle() -> void:
	_section("idle players")

	var node := _make_match(_quick_rules())
	node.config.idle_seconds = 2.0
	node.start(0)
	node.add_player("alice", "Alice", 0)
	node.add_player("bob", "Bob", 0)
	var from := _advance(node, 1, 150)
	_check(node.state == GSMatch.State.LIVE, "the round is live")

	node.note_activity("alice", from)
	node.note_activity("bob", from)
	var told: Array[String] = []
	var ticks: Array[int] = []
	var now := [from]
	node.player_idle.connect(
		func(key: String) -> void:
			told.append(key)
			ticks.append(now[0])
	)

	for tick in range(from, from + 5 * TICK_RATE):
		now[0] = tick

		if tick % (TICK_RATE / 2) == 0:
			node.note_activity("alice", tick)

		node.tick(tick)

	_check(told == ["bob", "bob"], "only the silent player is told, once per idle period", str(told))
	_check(not ticks.is_empty() and ticks[0] >= from + 2 * TICK_RATE and ticks[0] < from + 3 * TICK_RATE,
		"within a second of the threshold", "%s from %d" % [str(ticks), from])
	node.queue_free()
	_done()


## A point the match collected and somebody else freed. With no spawns_ref the match gathers
## every point under the current scene, which in a process holding two games includes the
## other one's; game-hungario's solo mode change built a fresh client beside the old one, freed
## the old one, and the next round's `point.reset()` crashed the engine (signal 11).
func _test_freed_spawn_points() -> void:
	_section("a spawn point freed under the match is forgotten, not reset")

	var foreign := GSSpawnPoint.make(Vector3(5.0, 0.0, 0.0))
	foreign.name = "OtherGamesSpawn"
	add_child(foreign)
	var own := _make_match(_quick_rules())
	_check(own.spawn_points().has(foreign), "with no spawns_ref the match collects another game's point")

	var before := own.spawn_points().size()
	own.start(0)
	own.add_player("alice", "Alice", 0)
	own.add_player("bob", "Bob", 0)
	remove_child(foreign)
	foreign.free()

	var tick := _advance(own, 1, int(2.0 * float(TICK_RATE)))
	_check(own.state == GSMatch.State.LIVE, "the round still begins after it was freed", str(own.state))
	var left := own.spawn_points()
	_check(left.size() == before - 1 and left.all(func(p: GSSpawnPoint) -> bool: return is_instance_valid(p)),
		"and the freed point is gone from the list, the others kept", "%d of %d" % [left.size(), before])
	_check(own.choose_spawn("alice", tick) != null, "and a spawn is still chosen from them")
	_check(own.begin_round_now(tick + 1) and own.round_number == 2, "a round started now walks the list too")

	own.queue_free()
	remove_child(own)
	_done()
