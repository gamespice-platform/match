class_name ScoreboardRankChecks
extends RefCounted
## ranked() keeps its order under ties, and the table's answers match a plain walk of the records.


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
	var ordered := fast.size() == crowd.players().size()
	for i in range(1, fast.size()):
		ordered = ordered and _before(fast[i - 1], fast[i])
	test._check(ordered, "ranked() is ordered on 64 tied-heavy records")
	test.remove_child(crowd)
	crowd.queue_free()
	_check_table(test)


static func _before(a: GSPlayerScore, b: GSPlayerScore) -> bool:
	if a.score != b.score:
		return a.score > b.score
	if a.kills != b.kills:
		return a.kills > b.kills
	if a.deaths != b.deaths:
		return a.deaths < b.deaths
	return a.key < b.key


## Best score, records present, and those on teams 1 and 2, by a walk of the records.
static func _walked(board: GSScoreboard) -> Array:
	var out := [0, 0, 0, 0]
	for record in board.players():
		if not record.present or record.spectating:
			continue
		out[0] = maxi(out[0], record.score)
		out[1] += 1
		if record.team == 1 or record.team == 2:
			out[1 + record.team] += 1
	return out


## Each question answered from the table is a plain walk's, through every way a record changes.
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
		var fast := [board.best_score(), board.present_count(), board.count_on(1), board.count_on(2)]
		var near := board.near_limit(limit)
		same = same and fast == _walked(board)
		same = same and (near or board.best_score() < limit)
	test._check(same, "the native score table answers as a walk of the records does over 400 changes")
	test.remove_child(board)
	board.queue_free()
