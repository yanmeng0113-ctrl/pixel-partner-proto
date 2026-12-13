extends "res://scripts/main.gd"

# Exercise the game's own encounter, damage, turn, healing and aid code.
# No screen, effects, real timers, inventory commits or filesystem writes.
func _battle_sync_ui() -> void:
	pass

func _queue_strike(_target: TextureRect, _caption: String, _critical := false, _kind := "hit") -> void:
	pass

func _battle_fx(_target: TextureRect, _kind: String) -> void:
	pass

func _blog(_line: String, _color := INK) -> void:
	pass

func _battle_win() -> void:
	battle.over = true
	battle.victory = true

func _battle_lose() -> void:
	battle.over = true
	battle.victory = false

func _publish_qa_hook() -> void:
	pass
