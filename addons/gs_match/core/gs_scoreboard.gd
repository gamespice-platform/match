@tool
class_name GSScoreboard
extends Node

## Who is playing and how they are doing.
##
## [b]Records outlive disconnections.[/b] A player who drops and reconnects gets their
## kills back, because the alternative — dropping the record on disconnect — is a
## scoreboard that rewards rage-quitting and punishes a bad connection. The record is
## marked absent and swept when the match ends.
##
## [b]Keyed by a stable player key, never a peer id.[/b] See [GSPlayerScore].

const CHANNEL := "match.score"

## A record was created for a key that had none.
signal player_added(record: GSPlayerScore)

## A player disconnected. The record is kept.
signal player_left(record: GSPlayerScore)

## Any counter changed. Coalesced per call, not per field, so a HUD binding to it
## refreshes once per event rather than five times.
signal score_changed(record: GSPlayerScore)

@export_group("Limits")

## Records kept at once, including absent ones. Above any real server on purpose: this
## is a bound against a churn of thousands of joins, not a player cap. Default 512, 0 =
## unlimited; past it the longest-absent record goes, with a rate-limited warning.
@export_range(0, 4096, 8, "or_greater") var max_records: int = 512

## Absent records evicted past [member max_records], since start.
var evicted: int = 0
## Eviction warning rate limit: last warning (msec) and evictions since it.
var _evict_warn_ms: int = -1
var _evict_unwarned: int = 0

## Whether [method ranked] sorts in GameSpice Sim's `GSSimScoreRank` when that library is loaded: the same order as the
## script sort, found natively. A game binds this to a cvar; false keeps the script sort.
var native_rank: bool = true

## Whether the questions asked every tick ([method best_score], [method present_count], [method count_on], whether a score
## limit is near) are answered by GameSpice Sim's `GSSimScoreTable` when that library is loaded. The records write to it as
## they change whatever this says, so it can be switched in the middle of a match; false walks the records in script.
var native_table: bool = true

const TABLE_CLASS := &"GSSimScoreTable"
## The class's level this file is written for.
const TABLE_API := 1

var _table: RefCounted = _make_table()

var _ranker: RefCounted = null
var _rank_scores := PackedInt64Array()
var _rank_kills := PackedInt64Array()
var _rank_deaths := PackedInt64Array()
var _rank_keys := PackedStringArray()

## key -> [GSPlayerScore].
var _records: Dictionary = {}

## team id -> accumulated team score.
var _team_scores: Dictionary = {}


## Finds or creates a record.
##
## Creating on lookup rather than requiring an explicit add: every call site otherwise
## has to handle "the player is not on the scoreboard yet", and the one that forgets
## silently drops a kill.
func record_for(key: String, display_name: String = "") -> GSPlayerScore:
	var record: GSPlayerScore = _records.get(key)

	if record != null:
		if display_name != "":
			record.display_name = display_name
		return record

	if max_records > 0 and _records.size() >= max_records:
		_evict_absent()

	record = GSPlayerScore.make(key, display_name)
	_records[key] = record
	if _table != null:
		record.join_table(_table)
	player_added.emit(record)
	return record


func find(key: String) -> GSPlayerScore:
	return _records.get(key)


func has(key: String) -> bool:
	return _records.has(key)


## Marks a player present. What a join and a reconnect both call.
func join(key: String, display_name: String = "", team: int = 0) -> GSPlayerScore:
	var record := record_for(key, display_name)
	record.present = true

	if team > 0:
		record.team = team

	return record


func leave(key: String) -> void:
	var record: GSPlayerScore = _records.get(key)

	if record == null:
		return

	record.present = false
	record.streak = 0
	player_left.emit(record)


func forget(key: String) -> void:
	_drop(key)


## Drops the longest-absent records to make room.
##
## Absent records only: evicting a present player's record loses the score of someone
## who is still playing, which is far worse than losing a leaver's.
func _evict_absent() -> void:
	var absent: Array[String] = []

	for key in _records.keys():
		var record: GSPlayerScore = _records[key]
		if not record.present:
			absent.append(key)

	if absent.is_empty():
		_warn_full("scoreboard is full and every record is present; not evicting (max_records, 0 = unlimited)")
		return

	absent.sort_custom(func(a: String, b: String) -> bool:
		return (_records[a] as GSPlayerScore).last_active_tick \
			< (_records[b] as GSPlayerScore).last_active_tick
	)

	_drop(absent[0])
	evicted += 1
	_evict_unwarned += 1
	_warn_full("scoreboard full: absent players' scores evicted (raise max_records, 0 = unlimited)")


func _warn_full(text: String) -> void:
	var now_ms := Time.get_ticks_msec()
	if _evict_warn_ms >= 0 and now_ms - _evict_warn_ms < 10000:
		return
	_evict_warn_ms = now_ms
	GSLog.warn(CHANNEL, text, {"records": _records.size(), "max_records": max_records,
		"evicted_since_last_warning": _evict_unwarned, "evicted_total": evicted})
	_evict_unwarned = 0


# --- Events ----------------------------------------------------------------

## Records a kill. Returns the killer's record, or null for a world death.
##
## [param killer_key] empty, or equal to [param victim_key], is a suicide: the victim
## takes the death and, depending on [param suicide_penalty], loses a point. Handling
## both here rather than at the call site is what stops "the killer disconnected"
## being a crash.
func note_kill(
	killer_key: String,
	victim_key: String,
	tick: int,
	points: int = 1,
	suicide_penalty: int = -1,
	friendly_penalty: int = -1
) -> GSPlayerScore:
	var victim := record_for(victim_key)
	victim.note_death()
	victim.last_active_tick = tick

	if killer_key == "" or killer_key == victim_key:
		victim.suicides += 1
		victim.score += suicide_penalty
		score_changed.emit(victim)
		return null

	var killer := record_for(killer_key)
	killer.last_active_tick = tick

	if killer.team > 0 and killer.team == victim.team:
		killer.team_kills += 1
		killer.score += friendly_penalty
		# Deliberately not counted as a kill. A team kill that adds to the killer's
		# kill count makes farming team-mates a viable way up the scoreboard.
		score_changed.emit(killer)
		score_changed.emit(victim)
		return killer

	killer.note_kill(points)
	add_team_score(killer.team, points)

	score_changed.emit(killer)
	score_changed.emit(victim)
	return killer


func note_assist(key: String, tick: int, points: int = 0) -> void:
	if key == "":
		return

	var record := record_for(key)
	record.assists += 1
	record.score += points
	record.last_active_tick = tick
	score_changed.emit(record)


func note_damage(dealer_key: String, victim_key: String, amount: float) -> void:
	if dealer_key != "" and dealer_key != victim_key:
		record_for(dealer_key).damage_dealt += amount

	if victim_key != "":
		record_for(victim_key).damage_taken += amount


## Adds to a mode's own counter, and to the player's score.
##
## What a capture, a plant or a defuse uses. The counter name is the game's; GameSpice Match
## only guarantees it is carried and reported.
func note_objective(
	key: String,
	counter: StringName,
	tick: int,
	points: int = 0
) -> void:
	var record := record_for(key)
	record.extra[counter] = int(record.extra.get(counter, 0)) + 1
	record.note_extra()
	record.score += points
	record.last_active_tick = tick
	add_team_score(record.team, points)
	score_changed.emit(record)


func add_team_score(team: int, points: int) -> void:
	if team <= 0 or points == 0:
		return

	_team_scores[team] = int(_team_scores.get(team, 0)) + points
	if _table != null:
		_table.call(&"put_team", team, _team_scores[team])  # perf-lint: allow dynamic_call on a write only; gs-sim may be absent


func team_score(team: int) -> int:
	return int(_team_scores.get(team, 0))


func team_scores() -> Dictionary:
	return _team_scores.duplicate()


func set_team(key: String, team: int) -> void:
	var record := record_for(key)
	record.team = team
	score_changed.emit(record)


# --- Queries ---------------------------------------------------------------

func players() -> Array[GSPlayerScore]:
	var out: Array[GSPlayerScore] = []
	for key: String in _records:
		out.append(_records[key])
	return out


# The queries below walk the records in place (insertion order, as keys() would) instead of building
# players() first: they run every tick from the match, the team manager and the rules.
func present_players() -> Array[GSPlayerScore]:
	var out: Array[GSPlayerScore] = []
	for key: String in _records:
		var record: GSPlayerScore = _records[key]
		if record.present and not record.spectating:
			out.append(record)
	return out


func players_on(team: int) -> Array[GSPlayerScore]:
	var out: Array[GSPlayerScore] = []
	for key: String in _records:
		var record: GSPlayerScore = _records[key]
		if record.present and not record.spectating and record.team == team:
			out.append(record)
	return out


## How many present, playing records are on [param team]; [method players_on] without the list.
func count_on(team: int) -> int:
	if native_table and _table != null:
		return _table.call(&"count_on", team)  # perf-lint: allow dynamic_call one call for a walk of the records; gs-sim may be absent
	var n := 0
	for key: String in _records:
		var record: GSPlayerScore = _records[key]
		if record.present and not record.spectating and record.team == team:
			n += 1
	return n


func present_count() -> int:
	if native_table and _table != null:
		return _table.call(&"present_count")  # perf-lint: allow dynamic_call one call for a walk of the records; gs-sim may be absent
	var n := 0
	for key: String in _records:
		var record: GSPlayerScore = _records[key]
		if record.present and not record.spectating:
			n += 1
	return n


## Records sorted for display: score, then kills, then fewest deaths, then key.
##
## The final tie-break on the key is what makes this **stable across machines**. Two
## players tied on everything would otherwise be ordered by dictionary iteration order,
## which differs between a server and a client and produces a scoreboard where players
## visibly swap places for no reason.
func ranked() -> Array[GSPlayerScore]:
	var out := players()
	if native_rank and out.size() > 1:
		if _ranker == null and ClassDB.class_exists(&"GSSimScoreRank"):
			_ranker = ClassDB.instantiate(&"GSSimScoreRank")
		if _ranker != null:
			return _ranked_native(out)
	return _sorted_script(out)


## [method ranked] by the script sort alone: the specification the native order is held to, and what runs without GameSpice Sim.
func ranked_script() -> Array[GSPlayerScore]:
	return _sorted_script(players())


func _ranked_native(records: Array[GSPlayerScore]) -> Array[GSPlayerScore]:
	_rank_scores.resize(records.size())
	_rank_kills.resize(records.size())
	_rank_deaths.resize(records.size())
	_rank_keys.resize(records.size())
	for i in range(records.size()):
		var record := records[i]
		_rank_scores[i] = record.score
		_rank_kills[i] = record.kills
		_rank_deaths[i] = record.deaths
		_rank_keys[i] = record.key
	var order: PackedInt32Array = _ranker.call(&"order", _rank_scores, _rank_kills, _rank_deaths, _rank_keys)  # perf-lint: allow dynamic_call the native ranker is reached by name only
	var out: Array[GSPlayerScore] = []  # perf-lint: allow alloc the ranked list is the return value
	out.resize(order.size())
	for i in range(order.size()):
		out[i] = records[order[i]]
	return out


static func _sorted_script(out: Array[GSPlayerScore]) -> Array[GSPlayerScore]:
	out.sort_custom(func(a: GSPlayerScore, b: GSPlayerScore) -> bool:
		if a.score != b.score:
			return a.score > b.score
		if a.kills != b.kills:
			return a.kills > b.kills
		if a.deaths != b.deaths:
			return a.deaths < b.deaths
		return a.key < b.key
	)

	return out


## The player in front, or null when nobody is.
func leader() -> GSPlayerScore:
	var order := ranked()
	return null if order.is_empty() else order[0]


## The highest score any single player has. For a score-limit win condition.
func best_score() -> int:
	if native_table and _table != null:
		return _table.call(&"best_score")  # perf-lint: allow dynamic_call one call for a walk of the records; gs-sim may be absent
	var best := 0
	for key: String in _records:
		var record: GSPlayerScore = _records[key]
		if record.present and not record.spectating:
			best = maxi(best, record.score)
	return best


## Whether any player, or any team, is at [param limit]. False settles that no score limit is reached, under a rule that
## counts players and one that counts teams alike; without the native table it is always true, and the rule walks.
func near_limit(limit: int) -> bool:
	if native_table and _table != null:
		return _table.call(&"near", limit)  # perf-lint: allow dynamic_call one call for a walk of the records; gs-sim may be absent
	return true


## The native table (`GSSimScoreTable`) every record writes to, for a server that builds its score messages from it;
## null when the library lacks it or [member native_table] is off. Read it, never write it.
func score_table() -> RefCounted:
	return _table if native_table else null


static func _make_table() -> RefCounted:
	if not ClassDB.class_exists(TABLE_CLASS) \
			or ClassDB.class_get_integer_constant(TABLE_CLASS, &"API") != TABLE_API:
		return null
	return ClassDB.instantiate(TABLE_CLASS)


func _drop(key: String) -> void:
	var record: GSPlayerScore = _records.get(key)
	if record != null:
		record.leave_table()
	_records.erase(key)


func _clear_team_scores() -> void:
	_team_scores.clear()
	if _table != null:
		_table.call(&"clear_teams")  # perf-lint: allow dynamic_call on a write only; gs-sim may be absent


func leading_team() -> int:
	var best := 0
	var best_score_value := -2147483648

	for team in _team_scores.keys():
		var value := int(_team_scores[team])
		# Ties go to the lower team id, so two machines agree.
		if value > best_score_value or (value == best_score_value and int(team) < best):
			best_score_value = value
			best = int(team)

	return best


# --- Lifecycle -------------------------------------------------------------

## Zeroes every counter, keeping identities and teams. What a round reset does.
func reset_scores() -> void:
	for record in players():
		record.reset()
	_clear_team_scores()


## Drops absent records and zeroes everything. What a match end does.
func reset_match() -> void:
	for key in _records.keys():
		if not (_records[key] as GSPlayerScore).present:
			_drop(key)

	reset_scores()


func clear() -> void:
	for key: String in _records.keys():
		_drop(key)
	_clear_team_scores()


func describe() -> Dictionary:
	var rows := []
	for record in ranked():
		rows.append(record.to_dictionary())

	return {
		"records": _records.size(),
		"present": present_count(),
		"teams": team_scores(),
		"players": rows,
	}


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()
	out.append("  %-18s %4s %4s %4s %6s" % ["player", "K", "D", "A", "score"])

	for record in ranked():
		out.append("  %-18s %4d %4d %4d %6d%s" % [
			record.display_name.substr(0, 18),
			record.kills,
			record.deaths,
			record.assists,
			record.score,
			"" if record.present else "  (gone)",
		])

	for team in _team_scores.keys():
		out.append("  team %-13d %19d" % [int(team), int(_team_scores[team])])

	return out
