class_name SeriesCapChecks
extends RefCounted
## A series ends at its round cap, and a refused join leaves no record.


static func run(test: Node) -> void:
	var refused: GSMatch = test._make_match(test._quick_rules(), true)
	refused.rules.team_based = true
	var added: GSResult = refused.add_player("carol", "Carol", 0, 99)
	test._check(not added.ok and not refused.scoreboard.has("carol"), "a refused join leaves no record")

	var rules := GSMatchRules.team_deathmatch(2)
	rules.warmup_sec = 0.5
	rules.countdown_sec = 0.2
	rules.time_limit_sec = 2.0
	rules.min_players = 2
	rules.rounds_to_win = 2
	rules.intermission_sec = 0.5
	rules.match_end_sec = 0.5

	var capped: GSMatch = test._make_match(rules, true)
	capped.start(0)
	capped.add_player("alice", "Alice", 0, 1)
	capped.add_player("bob", "Bob", 0, 2)
	var ended: Array = []
	capped.match_ended.connect(func(winner: int, _outcome: int) -> void: ended.append(winner))
	var tick: int = test._advance(capped, 1, 80)
	for kill in range(2):
		capped.report_kill("alice", "bob", &"rifle", tick)
		tick = test._advance(capped, tick, 20)
	var _t := _advance_to_end(capped, tick)
	test._check(capped.round_number == 3 and ended == [1], "two drawn rounds after a red one: red takes the match", "%d %s" % [capped.round_number, str(ended)])

	var drawn: GSMatch = test._make_match(rules, true)
	drawn.start(0)
	drawn.add_player("alice", "Alice", 0, 1)
	drawn.add_player("bob", "Bob", 0, 2)
	var _u := _advance_to_end(drawn, 1)
	test._check(drawn.state == GSMatch.State.MATCH_END and drawn.last_winner() == 0, "a series of draws ends at the cap, level")


static func _advance_to_end(node: GSMatch, from: int) -> int:
	var at := from
	while node.state != GSMatch.State.MATCH_END and at < from + 2000:
		node.tick(at)
		at += 1
	return at
