extends "res://scripts/main.gd"

# Native regressions exercise browser confirmation transitions without a browser database.
var test_confirmation := "saved"

func _browser_save_state() -> String:
	return test_confirmation
