class_name ScoreboardRankChecks
extends RefCounted
## ranked() is the script sort's order whichever path runs it (the native one when GameSpice Sim is loaded).


static func run(test: Node) -> void:
	var crowd := GSScoreboard.new()
	test.add_child(crowd)
	var rng := RandomNumberGenerator.new()
	rng.seed = 64
	for i in 64:
		var rec := crowd.record_for("p%d" % rng.randi_range(0, 999))
		rec.score = rng.randi_range(0, 3)
		rec.kills = rng.randi_range(0, 2)
		rec.deaths = rng.randi_range(0, 2)
	var fast := crowd.ranked()
	var slow := crowd.ranked_script()
	var same := fast.size() == slow.size()
	for i in range(mini(fast.size(), slow.size())):
		same = same and fast[i] == slow[i]
	test._check(same, "ranked() matches the script sort on 64 tied-heavy records")
	crowd.native_rank = false
	test._check(crowd.ranked() == slow, "native_rank = false sorts in script")
	test.remove_child(crowd)
	crowd.queue_free()
	_check_table(test)


## Each question answered from the native table is the script's, through every way a record changes.
static func _check_table(test: Node) -> void:
	var board := GSScoreboard.new()
	test.add_child(board)
	var rng := RandomNumberGenerator.new()
	rng.seed = 71
	var same := true
	for step in 400:
		var rec := board.record_for("%d" % rng.randi_range(1, 24))
		match rng.randi_range(0, 8):
			0: rec.team = rng.randi_range(0, 3)
			1: rec.present = not rec.present
			2: rec.spectating = not rec.spectating
			3: board.note_objective(rec.key, &"captures", rng.randi_range(0, 5), step)
			4: board.forget(rec.key)
			5: rec.reset()
			6: board.add_team_score(rng.randi_range(1, 3), 1)
			7: rec.score -= 3
			8: rec.score += rng.randi_range(0, 9)
		if step == 300:
			board.reset_match()
		var limit := rng.randi_range(1, 60)
		board.native_table = true
		var fast := [board.best_score(), board.present_count(), board.count_on(1), board.count_on(2)]
		var near := board.near_limit(limit)
		board.native_table = false
		same = same and fast == [board.best_score(), board.present_count(), board.count_on(1), board.count_on(2)]
		same = same and (near or board.best_score() < limit)
	same = same and (ClassDB.class_exists(GSScoreboard.TABLE_CLASS) or OS.has_environment("CI"))
	test._check(same, "the native score table answers as the script does over 400 changes")
	test.remove_child(board)
	board.queue_free()
