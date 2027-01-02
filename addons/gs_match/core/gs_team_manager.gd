@tool
class_name GSTeamManager
extends Node

## Who is on which side, and keeping the sides even.
##
## [b]Every decision here is deterministic given the scoreboard.[/b] Assignment picks
## the smallest team and breaks ties on the lower id; autobalance picks the
## longest-serving player on the larger team and breaks ties on the key. Neither uses
## randomness, because a server and a client that disagree about which team someone is
## on disagree about friendly fire — which is a player who cannot damage the enemy and
## can damage their own side.

const CHANNEL := "match.teams"

## A player's team changed. [param forced] distinguishes autobalance from a choice.
signal team_changed(key: String, from_team: int, to_team: int, forced: bool)

## Autobalance moved someone. Emitted in addition to [signal team_changed] so a game
## can apologise to them specifically.
signal balanced(key: String, to_team: int)

@export_group("Teams")

## The sides. [b]Assigning a new list re-indexes it.[/b] The index used to be built
## once, on first read, so a game that assigned its own teams after anything had asked
## (a match node in the tree, a scoreboard) kept the old ones: mg-buses-from-hell
## called its drivers and runners "Red" and "Blue" on every world, server included,
## because the ids matched and only the names were stale (`[team-reindex-1]`). Editing
## the array in place (`teams.append`) does not pass through here; call [method reindex]
## after doing that.
@export var teams: Array[GSTeam] = []:
	set(value):
		teams = value
		_indexed = false

@export_group("Balance")

## Keep the sides within this many players of each other. Zero disables balancing.
@export_range(0, 8, 1) var max_difference: int = 1

## Move players to enforce it, rather than only refusing joins that would break it.
##
## Off is friendlier and drifts: refusing joins alone cannot fix an imbalance created
## by people leaving, which is how a game ends up 6-versus-2 with nobody having done
## anything wrong.
@export var force_balance: bool = true

## Do not move a player who has been on their team fewer than this many ticks.
##
## Being switched immediately after switching is the single most annoying thing an
## autobalancer does, and without a grace period two joins in a row can produce it.
@export_range(0, 36000, 60) var balance_grace_ticks: int = 1800

@export_group("Joining")

## Let a player pick their team. Off assigns everyone.
@export var allow_choice: bool = true

## Where a player with no team goes. Zero means "assign the smallest".
@export_range(0, 32, 1) var default_team: int = 0

## Where the scores and the roster live. Required.
var scoreboard: GSScoreboard = null

## key -> tick they joined their current team, for the grace period.
var _joined_at: Dictionary = {}

var _by_id: Dictionary = {}
var _indexed: bool = false


# hot-script: hook asked by gs-sim only where a game overrides it. Per-tick work here: WRITE IT IN RUST.
func reindex() -> void:
	GSSimMatchTick.index_teams(teams, _by_id)
	_indexed = true


# hot-script: rules runs on an event: join, switch or round start. Per-tick work here: WRITE IT IN RUST.
func _ensure_indexed() -> void:
	if not _indexed:
		reindex()


# hot-script: rules runs on an event: join, switch or round start. Per-tick work here: WRITE IT IN RUST.
func team(id: int) -> GSTeam:
	_ensure_indexed()
	return _by_id.get(id)


# hot-script: hook asked by gs-sim only where a game overrides it. Per-tick work here: WRITE IT IN RUST.
func team_ids() -> Array[int]:
	_ensure_indexed()
	var out: Array[int] = []
	GSSimMatchTick.sorted_team_ids(_by_id, out)
	return out


## Team ids that count for balance and for winning. Excludes spectators.
# hot-script: hook asked by gs-sim only where a game overrides it. Per-tick work here: WRITE IT IN RUST.
func playing_team_ids() -> Array[int]:
	var out: Array[int] = []
	GSSimMatchTick.sides_playing(self, out)
	return out


func is_team_mode() -> bool:
	return playing_team_ids().size() >= 2


# hot-script: rules runs on an event: join, switch or round start. Per-tick work here: WRITE IT IN RUST.
func count_on(id: int) -> int:
	return scoreboard.count_on(id) if scoreboard != null else 0


# hot-script: rules runs on an event: join, switch or round start. Per-tick work here: WRITE IT IN RUST.
func team_of(key: String) -> int:
	if scoreboard == null:
		return 0
	var record := scoreboard.find(key)
	return record.team if record != null else 0


## What [GSDamageResolver.team_of] wants. Bind this and friendly fire works.
func team_lookup() -> Callable:
	return func(id: Variant) -> int:
		return team_of(str(id))


# --- Assignment ------------------------------------------------------------

## The team a joining player should go on.
##
## The smallest playing team, ties to the lower id. Deterministic on purpose — see the
## class documentation.
func smallest_team() -> int:
	var best := 0
	var best_count := 2147483647

	for id in playing_team_ids():
		var team_res := team(id)

		if team_res.max_players > 0 and count_on(id) >= team_res.max_players:
			continue

		var count := count_on(id)

		if count < best_count:
			best_count = count
			best = id

	return best


## Puts a player on a team. Returns the team they ended up on, or 0.
func assign(key: String, tick: int, wanted: int = 0) -> GSResult:
	if scoreboard == null:
		return GSResult.fail(GSError.CODE_STATE, "No scoreboard.")

	var target := wanted

	if target > 0 and not allow_choice:
		target = 0

	if target > 0:
		var chosen := team(target)

		if chosen == null:
			return GSResult.fail(
				GSError.CODE_INVALID, "No team %d." % target
			)

		if not chosen.is_spectator and not _has_room(target, key):
			return GSResult.fail(
				GSError.CODE_FORBIDDEN,
				"Team %s is full." % chosen.display_name
			)

		if (
			max_difference > 0
			and not chosen.is_spectator
			and _would_unbalance(target, key)
		):
			return GSResult.fail(
				GSError.CODE_FORBIDDEN,
				"Team %s would be too far ahead in numbers." % chosen.display_name
			)
	else:
		target = default_team if default_team > 0 else smallest_team()

	if target <= 0:
		return GSResult.fail(
			GSError.CODE_STATE, "There is no team with room."
		)

	return _place(key, target, tick, false)


# hot-script: rules runs on an event: join, switch or round start. Per-tick work here: WRITE IT IN RUST.
func _place(key: String, target: int, tick: int, forced: bool) -> GSResult:
	var record := scoreboard.record_for(key)
	var previous := record.team

	if previous == target:
		return GSResult.success(target)

	record.team = target
	record.spectating = team(target) != null and team(target).is_spectator
	record.streak = 0
	_joined_at[key] = tick

	team_changed.emit(key, previous, target, forced)

	if forced:
		balanced.emit(key, target)

	return GSResult.success(target)


# hot-script: rules runs on an event: join, switch or round start. Per-tick work here: WRITE IT IN RUST.
func _has_room(id: int, key: String) -> bool:
	var chosen := team(id)

	if chosen == null:
		return false

	if chosen.max_players <= 0:
		return true

	# A player already on the team is not taking a new slot. Without this, switching
	# to a full team you are already on is refused, which is a confusing no-op.
	var occupied := count_on(id)

	if team_of(key) == id:
		occupied -= 1

	return occupied < chosen.max_players


## Whether putting [param key] on [param id] would push the sides too far apart.
func _would_unbalance(id: int, key: String) -> bool:
	var current := team_of(key)
	var after := count_on(id) + (0 if current == id else 1)
	var smallest := 2147483647

	for other in playing_team_ids():
		if other == id:
			continue
		var count := count_on(other) - (1 if current == other else 0)
		smallest = mini(smallest, count)

	if smallest == 2147483647:
		return false

	return after - smallest > max_difference


# --- Balancing -------------------------------------------------------------

## Whether the sides are within [member max_difference] of each other.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func is_balanced() -> bool:
	return GSSimMatchTick.sides_balanced(self)


## Moves players until the sides are even. Returns how many were moved.
##
## [b]Call this between rounds, not during one.[/b] Switching someone mid-fight takes
## a player who was winning a duel and puts them on the other side of it. The state
## machine calls it at round start; a game that wants it more often can, and should
## think about that first.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func rebalance(tick: int) -> int:
	if not force_balance or max_difference <= 0 or scoreboard == null:
		return 0

	var done := GSSimMatchTick.balance_sides(self, tick)

	if done.y != 0:
		# Everyone on the larger team is inside their grace period. Leaving it
		# uneven for now is better than switching someone who just switched.
		GSLog.debug(
			CHANNEL, "cannot balance: every candidate is inside the grace period"
		)

	return done.x


# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func _extreme_team(largest: bool) -> int:
	return GSSimMatchTick.extreme_side(self, largest)


## Who to move off an oversized team.
##
## The player who has been on it longest, ties broken on the key so two machines
## agree. Longest-serving rather than newest: the newest arrival is the one most
## likely to have just been assigned there by [method assign], and moving them
## immediately is the annoying case the grace period exists to prevent.
# hot-script: rules runs at load, on an event or for tools. Per-tick work here: WRITE IT IN RUST.
func _balance_candidate(from_team: int, tick: int) -> String:
	return GSSimMatchTick.balance_candidate(self, from_team, tick)


func forget(key: String) -> void:
	_joined_at.erase(key)


func validate() -> GSResult:
	reindex()

	if teams.is_empty():
		return GSResult.success(null)

	var seen := {}

	for team_res in teams:
		if team_res == null:
			return GSResult.fail(GSError.CODE_INVALID, "A null team.")

		var res := team_res.validate()

		if not res.ok:
			return res

		if seen.has(team_res.id):
			return GSResult.fail(
				GSError.CODE_INVALID, "Team id %d is declared twice." % team_res.id
			)

		seen[team_res.id] = true

	return GSResult.success(teams.size())


func describe() -> Dictionary:
	var out := {}

	for id in team_ids():
		out[str(id)] = {
			"name": team(id).display_name,
			"players": count_on(id),
			"score": scoreboard.team_score(id) if scoreboard != null else 0,
		}

	return {
		"teams": out,
		"balanced": is_balanced(),
		"team_mode": is_team_mode(),
	}


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()

	for id in team_ids():
		out.append("  %-10s %2d players  %5d points" % [
			team(id).display_name,
			count_on(id),
			scoreboard.team_score(id) if scoreboard != null else 0,
		])

	if not is_balanced():
		out.append("  (unbalanced)")

	return out
