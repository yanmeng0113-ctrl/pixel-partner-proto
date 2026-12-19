extends SceneTree

const Match = preload("res://scripts/wild_match.gd")
var failed := false

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		print("FAIL ", message)

func pet(species: String, advanced: bool, skills: Array, id := "lead") -> Dictionary:
	return {"species":species, "name":species, "id":id, "skills":skills,
		"stage":2 if advanced else 1, "level":30 if advanced else 1,
		"float":1.3 if advanced else 0.89, "bond":180 if advanced else 0}

func _run() -> void:
	var sim = load("res://qa/wild_match_main.gd").new()
	sim.rng.seed = 213716
	var legacy := {"battles":20, "battles_won":20}
	check(Match.rating(legacy)==0 and Match.rating({"wild_rating":"bad"})==0, "neutral start for old saves")
	check(Match.rating({"wild_rating":-1000})==Match.MIN_RATING, "clamp low")
	check(Match.rating({"wild_rating":1000})==Match.MAX_RATING, "clamp high")
	for win in [true, true, true, false, false]:
		Match.settle(legacy, win)
	check(legacy.wild_rating == 0, "target win rate holds the rating")
	# Fixed seeds, fresh isolated single-pet saves. Explicit choice is respected;
	# compare the real guard -> burst -> auto path without forcing a battle outcome.
	for species in ["cat","dog","rabbit","goldfish","turtle"]:
		var lead := pet(species, false, [])
		lead["guide_evo"] = true
		lead["battles"] = 0
		var fresh := {"pets":[lead],"battles":0,"guide_done":true}
		var fresh_wins := 0
		var regular_elites := 0
		for i in 60:
			sim.rng.seed = 121900 + i
			sim._prepare_encounter(GameData.CHAPTERS[0], lead, [], fresh, "cat:orange")
			check(sim.battle.foe.temper == "初阶" and sim.battle.foe.pet.level == 1 and sim.battle.foe.pet.species == "cat", "first match honours selection and introductory level")
			while not sim.battle.over and sim.battle.round < 100:
				if sim.battle.round == 0: sim._battle_round("guard")
				elif sim.battle.round == 1: sim._battle_round("burst" if int(sim.battle.me.energy)>=2 else "hit")
				else: sim._battle_round()
			fresh_wins += int(sim.battle.get("victory",false))
			var played := fresh.duplicate(true)
			played["battles"] = 1
			sim.rng.seed = 121900 + i
			sim._prepare_encounter(GameData.CHAPTERS[0], lead, [], played, "goldfish:goldfish")
			regular_elites += int(sim.battle.foe.temper == "精英")
		print("INTRO ",species, " wins=",fresh_wins, "/60 regular_elites=",regular_elites)
		check(fresh_wins >= 45 and regular_elites > 0, "introductory match approachable without changing returning matches: "+species)
	sim.rng.seed = 213716
	var total := 0
	var wins := 0
	var n := 400
	for ch in GameData.CHAPTERS:
		for build in ["starter", "evolved", "support", "active", "guard", "speed", "fish", "max", "swap"]:
			var lead := pet("cat", build != "starter", [])
			var others: Array = []
			match build:
				"support", "active":
					lead.skills = ["guwu", "mengyao"]
					others = [pet("dog", true, [], "p2"), pet("turtle", true, [], "p3")]
				"max", "swap":
					lead = pet("turtle", true, ["zhiyu", "tiebi", "jifengshan", "guwu"])
					others = [pet("dog", true, ["zhiyu", "mengyao", "guwu", "tiebi"], "p2")]
				"guard": lead = pet("turtle", true, ["zhiyu", "tiebi"])
				"speed": lead = pet("rabbit", true, ["jifengshan", "guwu"])
				"fish": lead = pet("goldfish", false, [])
			root.get_node("State").data.pets = [lead] + others
			var original := lead.duplicate(true)
			var save := {}
			var won := 0
			var rounds := 0
			var longest := 0
			for i in n:
				sim._prepare_encounter(ch, lead, others, save)
				while not sim.battle.over and sim.battle.round < 150:
					if build == "swap" and sim.battle.swap_cd == 0 and sim.battle.round > 0 and sim.battle.me.hp < sim.battle.me.max_hp * 0.6:
						sim._battle_apply_swap(sim.battle.partners[0])
					if build in ["active", "max", "swap"]:
						sim._battle_aid()
					sim._battle_round()
				if not sim.battle.over:
					check(false, "stalled " + ch.id + " " + build)
					break
				var victory: bool = sim.battle.victory
				check((sim.battle.foe.hp == 0) == victory and (sim.battle.me.hp == 0) != victory, "HP decides outcome")
				Match.settle(save, victory)
				longest = maxi(longest,sim.battle.round)
				rounds += int(sim.battle.round)
				won += int(victory)
			check(original == lead, "matching leaves the pet unchanged")
			var rate := float(won) / n
			print("TRIAL ", ch.id, " ", build, " ", won, "/", n, " rate=", rate, " avg_rounds=", snappedf(float(rounds)/n,0.01), " longest=", longest, " rating=", Match.rating(save))
			check(rate >= 0.53 and rate <= 0.63, ch.id + " " + build + " win rate")
			total += n
			wins += won
	print("TOTAL ",wins,"/",total)
	sim.free()
	if not failed:
		print("WILD_MATCH_PASS")
	quit(1 if failed else 0)
