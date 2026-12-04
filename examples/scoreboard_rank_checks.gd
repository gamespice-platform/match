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
