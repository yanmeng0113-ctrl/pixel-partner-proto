extends SceneTree
## This runs in a temporary project with ONLY the two pure runtime scripts.
## Enumerate every legal move/history from the live Godot rules, not a hand translation.
const Trial = preload("res://scripts/skill_trial.gd")
const Tactics = preload("res://scripts/battle_tactics.gd")
const KEYS := {"hit":"H","guard":"G","burst":"B","heal":"R"}

func _initialize() -> void:
	var drills := {}
	for sid in Trial.DRILLS:
		var states := {}
		walk(sid, [], "", states)
		drills[sid] = {"config":Trial.DRILLS[sid],"states":states}
	var file := FileAccess.open("res://output.json", FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(JSON.stringify(drills, "", true))
	file.close()
	quit(0)

func walk(id: String, route: Array, key: String, states: Dictionary) -> void:
	var drill := Trial.new(id)
	var beats := []
	for move in route:
		beats = drill.play(move)
	var node := {
		"hp":drill.me.hp, "foe":drill.foe_hp, "turn":drill.turn, "energy":drill.me.energy,
		"won":drill.won,"done":drill.done, "reason":drill.reason,"result":drill.result,
		"learned":drill.learned_example, "beats":beats,"options":{}
	}
	states[key] = node
	if drill.done:
		return
	node["threat"] = Tactics.THREATS[drill.threat()]
	node["comparison"] = drill.comparison()
	for move in KEYS:
		if move == "heal" and id != "zhiyu":
			continue
		var p := drill.preview(move, [id])
		var next := key + str(KEYS[move]) if drill.legal(move) else ""
		node.options[move] = {"next":next,"title":Tactics.title([id],move), "deal":p.deal,"take":p.take,"heal":p.heal,"first":p.first,"cooldown":drill.me.heal_cd}
		if next != "":
			walk(id, route+[move],next,states)
