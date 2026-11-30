extends Node

## Local username accounts, recovery questions, and Wrench Points.
## Saved at user://shift_rig_accounts.json.

const PATH := "user://shift_rig_accounts.json"
const INVITE_PATH := "user://shift_rig_invites.json"
const DIVISIONS: PackedStringArray = ["junker", "rigger", "mechy", "former", "tuner"]
const QUESTIONS: PackedStringArray = [
	"What was the name of your first cart?",
	"What city did you learn to drive in?",
	"What is your favorite tool?",
]

var guest := true
var profile_name := ""
var division := 0
var tier := 3
var wp := 0
var last_user := ""

var _accounts: Array = []
var _invites: Array = []


func _ready() -> void:
	_load()
	_load_invites()


func questions() -> PackedStringArray:
	return QUESTIONS


func display_name() -> String:
	if profile_name == "":
		return "Guest"
	return profile_name


func has_profile() -> bool:
	return not guest and profile_name != ""


func rank_text() -> String:
	if not has_profile():
		return "guest"
	return _format_rank(division, tier, wp)


func continue_as_guest() -> void:
	guest = true
	profile_name = "Guest"
	division = 0
	tier = 3
	wp = 0


func create_account(username: String, password: String, question: int, answer: String, custom_question: String = "") -> String:
	var cleaned := _clean_name(username)
	var name_error := _validate_name(cleaned)
	if name_error != "":
		return name_error
	if _find(cleaned) >= 0:
		return "That username is already in use."
	var pass_error := _validate_password(password)
	if pass_error != "":
		return pass_error
	var written := custom_question.strip_edges()
	var stored_question := question
	if question == QUESTIONS.size() or written != "":
		if written.length() < 3 or written.length() > 80:
			return "Write a recovery question, 3 to 80 characters."
		stored_question = QUESTIONS.size()
	elif question < 0 or question >= QUESTIONS.size():
		return "Pick a recovery question."
	var recovered := answer.strip_edges()
	if recovered.length() < 2:
		return "Enter a recovery key."
	var question_text := ""
	if stored_question == QUESTIONS.size():
		question_text = written
	var row := {
		"username": cleaned,
		"password": _hash(password),
		"question": stored_question,
		"question_text": question_text,
		"answer": _hash(recovered.to_lower()),
		"division": 0,
		"tier": 3,
		"wp": 0,
	}
	_accounts.append(row)
	_save()
	_adopt(row)
	return ""


func login(username: String, password: String) -> String:
	var index := _find(username)
	if index < 0:
		return "Those details did not match an account."
	var row: Dictionary = _accounts[index]
	if str(row.get("password", "")) != _hash(password):
		return "Those details did not match an account."
	_adopt(row)
	return ""


func recovery_prompt(username: String) -> Dictionary:
	var index := _find(username)
	if index < 0:
		return {"found": false, "custom": false, "question": 0, "text": ""}
	var row: Dictionary = _accounts[index]
	var stored := int(row.get("question", 0))
	var written := str(row.get("question_text", "")).strip_edges()
	if written != "" or stored == QUESTIONS.size():
		return {"found": true, "custom": true, "question": QUESTIONS.size(), "text": written}
	if stored < 0 or stored >= QUESTIONS.size():
		stored = 0
	return {"found": true, "custom": false, "question": stored, "text": QUESTIONS[stored]}


func reset_password(username: String, question: int, answer: String, new_password: String, custom_question: String = "") -> String:
	var index := _find(username)
	if index < 0:
		return "Those details did not match an account."
	var row: Dictionary = _accounts[index]
	var pass_error := _validate_password(new_password)
	if pass_error != "":
		return pass_error
	var stored_text := str(row.get("question_text", "")).strip_edges()
	var question_ok := false
	if stored_text != "":
		question_ok = stored_text.to_lower() == custom_question.strip_edges().to_lower()
	else:
		question_ok = int(row.get("question", -1)) == question
	var recovered := answer.strip_edges().to_lower()
	if not question_ok or str(row.get("answer", "")) != _hash(recovered):
		return "The recovery key did not match."
	row["password"] = _hash(new_password)
	_accounts[index] = row
	_save()
	_adopt(row)
	return ""


func apply_ranked(won: bool, bonus: int = 0) -> Dictionary:
	if not has_profile():
		return {"delta": 0, "bonus": 0, "rank": rank_text()}
	var index := _find(profile_name)
	if index < 0:
		return {"delta": 0, "bonus": 0, "rank": rank_text()}
	var row: Dictionary = _accounts[index]
	var before := _total_of(int(row.get("division", 0)), int(row.get("tier", 3)), int(row.get("wp", 0)))
	var extra := clampi(bonus, 0, 3)
	var swing := 20 if won else -20
	var after_result := maxi(before + swing, 0)
	var total := after_result + extra
	var applied := total - before
	var split := _split_total(total)
	row["division"] = split.division
	row["tier"] = split.tier
	row["wp"] = split.wp
	_accounts[index] = row
	_save()
	_adopt(row)
	return {"delta": applied, "bonus": extra, "rank": rank_text()}


func leaderboard(filter: String) -> Array:
	var needle := filter.strip_edges().to_lower()
	var rows: Array = []
	for row in _accounts:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var uname := str(row.get("username", ""))
		if needle != "" and not uname.to_lower().contains(needle):
			continue
		rows.append(row)
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ta := _total_of(int(a.get("division", 0)), int(a.get("tier", 3)), int(a.get("wp", 0)))
		var tb := _total_of(int(b.get("division", 0)), int(b.get("tier", 3)), int(b.get("wp", 0)))
		if ta != tb:
			return ta > tb
		return str(a.get("username", "")).nocasecmp_to(str(b.get("username", ""))) < 0
	)
	var listed: Array = []
	var place := 1
	for row in rows:
		listed.append({
			"place": place,
			"name": str(row.get("username", "")),
			"rank": _format_rank(int(row.get("division", 0)), int(row.get("tier", 3)), int(row.get("wp", 0))),
		})
		place += 1
	return listed


func known_user(username: String) -> bool:
	return _find(username) >= 0


func canonical_name(username: String) -> String:
	var index := _find(username)
	if index < 0:
		return ""
	var row: Dictionary = _accounts[index]
	return str(row.get("username", ""))


func send_invite(target: String) -> String:
	if not has_profile():
		return "Log in to invite a friend."
	var cleaned := canonical_name(target)
	if cleaned == "":
		return "No player uses that name."
	if cleaned.to_lower() == profile_name.to_lower():
		return "That name is you."
	for row in _invites:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var same_to := str(row.get("to", "")).to_lower() == cleaned.to_lower()
		var same_from := str(row.get("from", "")).to_lower() == profile_name.to_lower()
		if same_to and same_from:
			return "That invite is already waiting."
	_invites.append({"to": cleaned, "from": profile_name})
	_save_invites()
	return ""


func invites_for_me() -> PackedStringArray:
	var listed := PackedStringArray()
	if not has_profile():
		return listed
	var mine := profile_name.to_lower()
	for row in _invites:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		if str(row.get("to", "")).to_lower() != mine:
			continue
		listed.append(str(row.get("from", "")))
	return listed


func drop_invite(from_name: String) -> void:
	if not has_profile():
		return
	var mine := profile_name.to_lower()
	var sender := from_name.strip_edges().to_lower()
	var kept: Array = []
	for row in _invites:
		if typeof(row) != TYPE_DICTIONARY:
			kept.append(row)
			continue
		var to_me := str(row.get("to", "")).to_lower() == mine
		var from_them := str(row.get("from", "")).to_lower() == sender
		if to_me and from_them:
			continue
		kept.append(row)
	_invites = kept
	_save_invites()


func _load_invites() -> void:
	_invites = []
	if not FileAccess.file_exists(INVITE_PATH):
		return
	var file := FileAccess.open(INVITE_PATH, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_ARRAY:
		return
	for row in parsed:
		if typeof(row) == TYPE_DICTIONARY:
			_invites.append(row)


func _save_invites() -> void:
	var file := FileAccess.open(INVITE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(_invites))
	file.close()


func _adopt(row: Dictionary) -> void:
	guest = false
	profile_name = str(row.get("username", ""))
	division = int(row.get("division", 0))
	tier = int(row.get("tier", 3))
	wp = int(row.get("wp", 0))
	last_user = profile_name
	_save()


func _format_rank(div: int, step: int, points: int) -> String:
	var index := clampi(div, 0, DIVISIONS.size() - 1)
	return "%s %d  WP: %d" % [DIVISIONS[index], step, points]


func _total_of(div: int, step: int, points: int) -> int:
	if div >= 4 and step == 1 and points > 99:
		return 1400 + points
	return div * 300 + (3 - step) * 100 + points


func _split_total(total: int) -> Dictionary:
	if total >= 1500:
		return {"division": 4, "tier": 1, "wp": total - 1400}
	var div := int(total / 300.0)
	var rem := total % 300
	return {
		"division": div,
		"tier": 3 - int(rem / 100.0),
		"wp": rem % 100,
	}


func _find(username: String) -> int:
	var key := username.strip_edges().to_lower()
	if key == "":
		return -1
	for index in _accounts.size():
		var row = _accounts[index]
		if typeof(row) == TYPE_DICTIONARY and str(row.get("username", "")).to_lower() == key:
			return index
	return -1


func _clean_name(raw: String) -> String:
	return raw.strip_edges()


func _validate_name(cleaned: String) -> String:
	if cleaned.length() < 3 or cleaned.length() > 18:
		return "Use 3 to 18 letters, numbers, or spaces."
	for index in cleaned.length():
		var code := cleaned.unicode_at(index)
		var letter := (code >= 65 and code <= 90) or (code >= 97 and code <= 122)
		var digit := code >= 48 and code <= 57
		if not letter and not digit and code != 95 and code != 32:
			return "Use 3 to 18 letters, numbers, or spaces."
	return ""


func _validate_password(password: String) -> String:
	if password.length() < 4:
		return "Use at least 4 characters for the password."
	return ""


func _hash(text: String) -> String:
	return text.sha256_text()


func _load() -> void:
	_accounts = []
	if not FileAccess.file_exists(PATH):
		return
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	last_user = str(parsed.get("last_user", ""))
	var raw = parsed.get("accounts", [])
	if typeof(raw) != TYPE_ARRAY:
		return
	for row in raw:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var total := _total_of(int(row.get("division", 0)), int(row.get("tier", 3)), int(row.get("wp", 0)))
		var split := _split_total(maxi(total, 0))
		row["division"] = split.division
		row["tier"] = split.tier
		row["wp"] = split.wp
		_accounts.append(row)


func _save() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify({
		"last_user": last_user,
		"accounts": _accounts,
	}, "\t"))
	file.close()
