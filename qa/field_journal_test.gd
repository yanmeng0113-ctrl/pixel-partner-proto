extends SceneTree

const Journal = preload("res://scripts/field_journal.gd")
const DAY := "2026-12-13"
var st: Node
var main: Node
var failed := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, reason: String) -> void:
	if not ok:
		failed += 1
		print("FAIL ", reason)

func _catalogue() -> void:
	var samples := {}
	for entry in main.sample_entries:
		samples[Journal.key_for(entry)] = true
	var save: Dictionary = st.default_data()
	var sprites := {}
	var species := {}
	var pool := {}
	for area in GameData.CHAPTERS:
		for sid in area.wild:
			for coat in GameData.COATS[sid]:
				var key := "%s:%s" % [sid, coat.slug]
				Journal.note(save, key, area.id, DAY)
				pool[key] = true
	check(pool.size() == 5, "five combat entries")
	for area in GameData.CHAPTERS:
		for key in Journal.TRAILS[area.id]:
			check(not pool.has(key) and Journal.known(key), "one route per non-combat entry " + key)
			pool[key] = true
			check(Journal.visit(save, area.id, DAY) == key, "one fresh visitor at a time")
		check(Journal.visit(save, area.id, DAY) == "", "no phantom entries after completion")
	for sid in GameData.COATS:
		species[sid] = true
		for coat in GameData.COATS[sid]:
			var key := "%s:%s" % [sid, coat.slug]
			check(pool.has(key) and samples.has(key) and Journal.locations(key).length() > 5, "sample and route " + key)
			var evolved := GameData.stage2_pack(sid, coat.slug)
			for path in [main.PET_DIR + coat.pack + ".png", main.PE_DIR + evolved + ".png"]:
				check(ResourceLoader.exists(path) and not sprites.has(path), "unique sprite " + path)
				sprites[path] = true
	var p := Journal.snapshot(save)
	check(p.total == 31 and p.seen.size() == 31 and p.species_seen.size() == 9 and species.size() == 9 and sprites.size() == 62, "complete collection coverage")
	check(p.lit.is_empty() and save.pets.is_empty() and save.captures == 0 and save.battles == 0, "sightings alone give no ownership or rewards")
	check(Journal.valid_records(save.encounters), "complete journal is valid")
	print("CHECKED 9 species, 31 samples, 5 opponents, 26 route visitors and 62 portraits")

func _identity() -> void:
	var old := {"dex": {"cat:black": true, "cat:cow": false, "bogus": true},
		"pets": [{"species":"cat","coat":"orange","stage":2}, {"species":"cat","coat":"orange","stage":1}]}
	var original := old.duplicate(true)
	var p := Journal.snapshot(old)
	check(p.seen == p.lit and p.lit.size() == 2 and p.evolved.size() == 1 and p.forms["cat:orange"].stage == 2, "legacy flags and roster union, mature representative")
	check(not Journal.note(old, "cat:black", "park", DAY) and old == original, "legacy encounters have no fabricated origin")
	check(not Journal.note(old, "cat:invalid", "park", DAY), "no fallback coat")
	check(Journal.note(old, "cat:white", "park", DAY), "first encounter")
	check(not Journal.note(old, "cat:white", "upload", "2026-12-14") and old.encounters["cat:white"].source == "park" and old.encounters["cat:white"].date == DAY, "retain first place and date")
	check(not Journal.note(old, "cat:blue", "forest", "2026-02-29"), "invalid date")
	check(Journal.note(old, "cat:blue", "upload", "2028-02-29"), "leap day")
	for bad in [null, [], {"cat:white":true}, {"cat:ghost":{"source":"park","date":DAY}},
			{"cat:white":{"source":"bogus","date":DAY}}, {"cat:white":{"source":"park","date":5}},
			{"cat:white":{"source":"park","date":DAY,"photo":"private"}}]:
		check(not st._save_schema_valid({"encounters": bad}), "malformed records rejected")
	print("CHECKED migration, duplicate keys, first date and malformed records")

func _field() -> void:
	st.data = st.default_data()
	var pet: Dictionary = st._default_pet_template("pet_1")
	pet.merge({"name":"小橘","species":"cat","coat":"orange","photo_kind":"sample",
		"photo":"res://samples/sample_cat_orange_01.jpg","photo_hash":"test"}, true)
	check(st.commit_capture(pet), "initial capture")
	var start: Dictionary = st.data.duplicate(true)
	main.show_screen("explore")
	main._start_battle("forest")
	check(main.current_screen == "explore" and start == st.data, "locked map never gives a record")
	main._start_battle("park")
	main.bt_timer.stop()
	var key := Journal.key_for(main.battle.foe.pet)
	check(st.data.encounters.has(key) and not st.data.dex.has(key), "visible opponent before turn one")
	main._battle_flee()
	st.load_game()
	check(st.data.encounters.has(key) and st.data.battles == 0 and st.data.inventory == JSON.parse_string(JSON.stringify(start.inventory)) and st.data.pets.size() == 1, "flee keeps sighting only")
	check(not st.record_encounter(key, "field") and st.data.encounters[key].source == "park", "no duplicate or rewrite on repeated encounter")
	main._start_battle("park")
	main.bt_timer.stop()
	var foe := Journal.key_for(main.battle.foe.pet)
	main._battle_lose()
	check(st.data.encounters.has(foe) and not st.data.encounters.has("goldfish:goldfish"), "loss keeps opponent, grants no visitor")
	main.show_screen("explore")
	main._start_battle("park")
	main.bt_timer.stop()
	var before: Dictionary = st.data.duplicate(true)
	check(DirAccess.make_dir_absolute(st.SAVE_TMP_PATH) == OK, "block write in isolated user directory")
	check(not st.record_encounter("cat:white", "park") and st.data == before, "encounter write rolls back")
	main._battle_win()
	check(main.battle.has("settlement") and st.data == before, "failed reward and visit stay pending")
	var pending: Dictionary = main.battle.settlement.duplicate(true)
	check(DirAccess.remove_absolute(st.SAVE_TMP_PATH) == OK, "unblock isolated fixture")
	main._commit_battle_result()
	main._commit_battle_result()
	check(st.data == pending and main.battle.visitor == "goldfish:goldfish" and main.battle.result_text.contains("金鱼"), "retry commits identical visitor and reward once")
	check(st.data.battles_won == 1 and st.data.pets.size() == 1 and st.data.captures == 1, "visitor does not grant extra credit or a pet")
	main.show_screen("dex")
	main._dex_select(2, "")
	var tiles: Array = main.dex_body.find_children("*", "TextureButton", true, false)
	check(tiles.size() == st.data.encounters.size() - 1, "pending excludes owned and includes wild")
	main._dex_open("goldfish:goldfish")
	check(st.data == pending, "view is read only")
	main._dex_back()
	main._dex_select(0,"koi")
	check(main.dex_body.find_children("*","TextureButton",true,false).size() == 1, "species filter")
	var pack: Dictionary = st.export_bundle()
	check(st._import_schema_valid(pack), "fresh battle export is valid even before JSON round trip")
	pack = JSON.parse_string(JSON.stringify(pack))
	var bad := pack.duplicate(true)
	bad.save.encounters[key].source = "missing"
	check(not st.import_bundle(bad) and st.data == pending, "invalid import keeps current journal")
	st.data = st.default_data()
	check(st.import_bundle(pack), "import complete journal")
	st.load_game()
	st.load_game()
	check(st.data.encounters == pending.encounters and st.data.dex == pending.dex, "two reloads after export and import")
	var caught: Dictionary = pet.duplicate(true)
	caught.merge({"id":"pet_2","species":"goldfish","coat":"goldfish","photo_hash":"another",
		"photo":"res://samples/sample_goldfish_01.jpg","name":"小鱼"}, true)
	var count: int = st.data.encounters.size()
	check(st.commit_capture(caught), "capture after sighting")
	st.load_game()
	check(st.data.encounters.size() == count and st.data.encounters["goldfish:goldfish"].source == "park" and st.data.dex["goldfish:goldfish"], "seen becomes captured once and keeps wild origin")
	print("CHECKED map locks, flee, defeat, win, write failure and retry, filters, import, reload and capture")

func _run() -> void:
	st = root.get_node("State")
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	_catalogue()
	_identity()
	_field()
	await process_frame
	print("FIELD_JOURNAL_PASS" if not failed else "FIELD_JOURNAL_FAIL %d" % failed)
	quit(1 if failed else 0)
