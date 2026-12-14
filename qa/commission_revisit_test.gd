extends SceneTree
## Integration fixtures only: no uploads, network, or system clock changes.
const Growth = preload("res://scripts/partner_growth.gd")
var game: Node
var state: Node
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, detail: String) -> bool:
	if not ok:
		failures += 1
		print("FAIL ", detail)
	return ok

func _settle() -> void:
	for i in 5:
		await process_frame

func _button(text: String) -> Button:
	for button in game.com_body.find_children("*", "Button", true, false):
		if not button.is_queued_for_deletion() and button.is_visible_in_tree() and button.text == text:
			return button
	return null

func _data(idx: int, all_samples := true, uploads := 12) -> void:
	state.data = state.default_data()
	state.data.commission = {"idx": idx, "date": state.today_str(), "done": false, "claimed": false}
	state.data.guide_done = true
	state.data.battles_won = 20 if all_samples else 0
	state.data.battles = state.data.battles_won
	for entry in game.sample_entries:
		if not all_samples and not state._matches_commission(entry, state.data.commission):
			continue
		var pet: Dictionary = state._default_pet_template("pet_" + str(state.pets().size() + 1))
		pet.merge({"species": entry.species, "coat": entry.coat, "name": "旧档样本" + str(state.pets().size()),
			"photo_kind": "sample", "photo": "res://samples/" + entry.file,
			"photo_hash": "", "stage": 2 if all_samples else 1, "bond": 25 if all_samples else 0}, true)
		state.data.pets.append(pet)
		state.data.dex[pet.species + ":" + pet.coat] = true
	# In-memory capacity placeholders only; no photos sent or read.
	for i in uploads:
		var other: Dictionary = state._default_pet_template("upload_" + str(i))
		other.merge({"photo_kind": "upload", "name": "旧档专属" + str(i), "unverified": true}, true)
		state.data.pets.append(other)
	state.data.active_pet = state.data.pets[-1].id
	state.data.captures = state.pets().size()
	state.ensure_commission()
	game.show_screen("commission")

func _all_categories() -> void:
	for idx in GameData.COMMISSIONS.size():
		_data(idx)
		check(Growth.progress(state.data).full and state.pets().size() == 43, "12 slots full, 31 distinct samples")
		check(_button("去拍照收服") == null, "full capacity does not send players into a dead end")
		check(_button("去探索") == null, "no competing button bypasses partner selection")
		var go := _button("带它去探索")
		if not check(go != null, "existing partner route for day %d" % idx):
			continue
		go.pressed.emit()
		check(game.current_screen == "explore" and state.commission_matches(state.active_pet()), "matching partner selected")
		game._start_battle("park", true)
		game._battle_win()
		check(state.data.commission.done and state.data.commission.won and not state.data.commission.claimed, "daily victory complete")
		check(game.battle.result_text.contains("生境委托已完成"), "ready-to-claim feedback")
		await _settle()
		print("CHECKED daily ", idx, " ", GameData.COMMISSIONS[idx].partner, " with 31 samples and 12/12 slots")
	_data(1, false, 3)
	check(Growth.progress(state.data).full and _button("带它去探索") != null, "starter with two flying partners + 3/3 slots")
	_data(1, false, 0)
	check(_button("带它去探索") != null and _button("去拍照收服") != null, "actual capture remains optional if slots free")

func _negative_cases() -> void:
	_data(1, false, 3)
	var flying: Dictionary = game._commission_partner(state.data.commission)
	state.data.outing = {"phase": "away", "id": flying.id}
	check(game._commission_partner(state.data.commission).id != flying.id, "skip unavailable partners")
	state.data.erase("outing")
	# Stale/new-day control must not switch the leader or silently begin a battle.
	var stale := _button("带它去探索")
	var original: String = state.data.active_pet
	state.data.commission = {"idx": 4, "date": state.today_str(), "done": false, "claimed": false}
	stale.pressed.emit()
	check(state.data.active_pet == original and game.current_screen == "commission", "stale target cannot change the lead")
	_data(1, false, 3)
	var original_save: Dictionary = state.data.duplicate(true)
	check(DirAccess.make_dir_absolute(state.SAVE_TMP_PATH) == OK, "block partner switch")
	_button("带它去探索").pressed.emit()
	check(game.current_screen == "commission" and state.data == original_save, "failed partner switch never opens exploration")
	check(DirAccess.remove_absolute(state.SAVE_TMP_PATH) == OK, "allow partner switch")
	_button("带它去探索").pressed.emit()
	game._start_battle("park", true)
	game._battle_flee()
	check(not state.data.commission.done, "flee gives no task credit")
	game._start_battle("park", true)
	game._battle_lose()
	check(not state.data.commission.done, "defeat gives no task credit")
	game._start_battle("park", true)
	game.battle.commission_date = "2000-01-01"
	game._battle_win()
	check(not state.data.commission.done, "a battle from yesterday cannot complete today")
	game._start_battle("park", true)
	game.battle.commission_idx = 5
	game._battle_win()
	check(not state.data.commission.done, "a fight from another target cannot count")
	game._start_battle("park", true)
	game._battle_apply_swap(state.get_pet("upload_0"))
	game._battle_win()
	check(not state.data.commission.done, "unverified substitute at finish does not count")
	state.data.pets.remove_at(1)
	game._start_battle("park", true)
	game._battle_win()
	check(not state.data.commission.done and not game._commission_sample(state.data.commission).is_empty(),
		"still-available sample preserves original capture requirement")
	print("CHECKED available samples, away partner, stale target, retreat, defeat, midnight and substitute")

func _transaction() -> void:
	# Persist only real bundled samples to cover the legacy empty-hash path.
	_data(1, false, 0)
	_button("带它去探索").pressed.emit()
	game._start_battle("park", true)
	var old: Dictionary = state.data.duplicate(true)
	var disk := FileAccess.get_file_as_bytes(state.SAVE_PATH)
	check(DirAccess.make_dir_absolute(state.SAVE_TMP_PATH) == OK, "block isolated writes")
	game._battle_win()
	check(game.battle.has("settlement") and not state.data.commission.done and state.data == old, "write failure rolls back commission and win")
	check(FileAccess.get_file_as_bytes(state.SAVE_PATH) == disk, "failed result keeps old file")
	var rolled: Dictionary = game.battle.settlement.duplicate(true)
	check(DirAccess.remove_absolute(state.SAVE_TMP_PATH) == OK, "restore isolated writes")
	game._continue_from_battle()
	check(state.data == rolled and state.data.commission.done, "retry commits the exact rolled result")
	state.load_game()
	var date: String = state.data.commission.date
	check(state.data.commission.done and not state.data.commission.claimed, "earned commission survives reload")
	var materials: int = state.inv("evo_mat")
	var bond: int = state.active_pet().bond
	disk = FileAccess.get_file_as_bytes(state.SAVE_PATH)
	check(DirAccess.make_dir_absolute(state.SAVE_TMP_PATH) == OK, "block reward save")
	check(not state.claim_commission(date) and not state.data.commission.claimed, "failed claim remains retryable")
	check(state.inv("evo_mat") == materials and state.active_pet().bond == bond and FileAccess.get_file_as_bytes(state.SAVE_PATH) == disk, "failed claim no partial rewards")
	check(DirAccess.remove_absolute(state.SAVE_TMP_PATH) == OK, "unblock reward save")
	check(state.claim_commission(date) and not state.claim_commission(date), "one claim only")
	state.load_game()
	check(state.data.commission.claimed and not state.claim_commission(date) and state.inv("evo_mat") == materials + 2 and state.active_pet().bond == bond + 10, "no duplicates after reload")
	state.data.commission.date = "2000-01-01"
	var day: Dictionary = state.ensure_commission()
	check(not day.done and not day.claimed and not day.has("won") and not state.claim_commission("2000-01-01"), "new day resets eligibility")
	print("CHECKED legacy empty hashes, settlement and reward failures, exact retry, claim once, reload and next-day reset")

func _run() -> void:
	state = root.get_node("State")
	game = load("res://main.tscn").instantiate()
	root.add_child(game)
	await _settle()
	game.outing_timer.stop()
	await _all_categories()
	_negative_cases()
	_transaction()
	game.queue_free()
	await _settle()
	print("COMMISSION_REVISIT_PASS" if not failures else "COMMISSION_REVISIT_FAIL %d" % failures)
	quit(1 if failures else 0)
