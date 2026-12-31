class_name GSPlayerScore
extends GSSimPlayerScore

## One player's record for one match.
##
## [b]Keyed by a stable player key, never by a peer id.[/b] A peer id is reassigned the
## moment someone reconnects, and a scoreboard keyed by one hands the next player to
## join the previous player's kills. GameSpice Server's session ids and GameSpice User's scoped ids
## are both stable; a transport peer id is not.

## Stable identity. A GameSpice User scoped id, a GameSpice Server session id — whatever the game
## uses, as long as it survives a reconnect.
var key: String = ""

## Shown on a scoreboard. May change mid-match; nothing keys on it.
var display_name: String = ""

## Deaths caused by the player themselves or by the world. Counted in [member deaths]
## as well; this is the subset a scoreboard usually shows separately.
var suicides: int = 0

## Team-mates killed. Also in [member kills] unless the rules say otherwise — see
## [member GSMatchRules.friendly_kills_count].
var team_kills: int = 0

## Kills without dying. Reset on death.
var streak: int = 0

## Longest [member streak] this match.
var best_streak: int = 0

## Damage dealt and taken, for a scoreboard that shows it.
var damage_dealt: float = 0.0
var damage_taken: float = 0.0

## Tick this player last did anything, for idle detection.
var last_active_tick: int = 0

static func make(p_key: String, p_name: String = "") -> GSPlayerScore:
	var record := GSPlayerScore.new()
	record.key = p_key
	record.display_name = p_name if p_name != "" else p_key.substr(0, 8)
	return record


func to_dictionary() -> Dictionary:
	return {
		"key": key,
		"name": display_name,
		"team": team,
		"kills": kills,
		"deaths": deaths,
		"assists": assists,
		"score": score,
		"streak": streak,
		"best_streak": best_streak,
		"present": present,
		"spectating": spectating,
	}


func describe() -> Dictionary:
	var out := to_dictionary()
	out["suicides"] = suicides
	out["team_kills"] = team_kills
	out["damage_dealt"] = damage_dealt
	out["damage_taken"] = damage_taken
	out["extra"] = extra
	return out


func _to_string() -> String:
	return "GSPlayerScore(%s %d/%d/%d)" % [display_name, kills, deaths, assists]
