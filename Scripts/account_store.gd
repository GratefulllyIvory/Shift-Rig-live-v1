extends Node

## Local username accounts, recovery questions, and Wrench Points.
## Saved at user://shift_rig_accounts.json.

const PATH := "user://shift_rig_accounts.json"
const INVITE_PATH := "user://shift_rig_invites.json"
const WEB_ACCOUNTS := "shiftrig_accounts"
const WEB_INVITES := "shiftrig_invites"
const WEB_QUEUES := "shiftrig_queues"
const WEB_PARTY := "shiftrig_party"
const WEB_POSES := "shiftrig_poses"
const WEB_SHAPE_PAINTS := "shiftrig_shape_paints"
const WEB_MATCH := "shiftrig_match"
const WEB_BOARD := "shiftrig_board"
const PARTY_PATH := "user://shift_rig_party.json"
const BOARD_PATH := "user://shift_rig_board.json"
const POSE_PATH := "user://shift_rig_poses.json"
const SHAPE_PAINT_PATH := "user://shift_rig_shape_paints.json"
const MATCH_PATH := "user://shift_rig_match.json"
const PARTY_STALE := 120.0
# Public socket for two browsers. Empty keeps the same-computer channel only.
const RELAY_URL := "wss://shift-rig-relay.mochipop-shiftrig.workers.dev"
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
# Set before returning to the title so the account picker opens once.
var present_accounts := false

var _accounts: Array = []
var _invites: Array = []
var _invite_drop: Dictionary = {}
var _menu_wait := 0.0
var _share_stamp := ""
var _party_leader := ""
var _party_members: Array = []
var _party_stamp := ""
var _party_beat := 0.0
var _menu_dirty := false
var _nudge_queues := false
var _poses: Dictionary = {}
var _shape_paints: Dictionary = {}
var _pose_pull := 0.0
var _bus_ready := false
var _relay: WebSocketPeer
var _relay_id := ""
var _relay_seen_open := false
var _accounts_due := false
var _account_box: Dictionary = {}
var _relay_quiet := false
var _relay_wait := 0.0
var _relay_inbox: Array[String] = []
var _remote_names: Dictionary = {}
var _board: Dictionary = {}
var _board_send := 0.0
var _name_send := 0.0
var _match_round := ""
var _match_clock: Dictionary = {}
var _match_hits: Dictionary = {}
var _match_loads: Dictionary = {}


func _ready() -> void:
	_load()
	_load_board()
	_load_invites()
	_reload_shared()
	_reload_party()
	_install_bus()
	_menu_wait = 0.4


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST:
		return
	if DisplayServer.get_name() == "headless":
		return
	release_party()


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


# Drop the live session. The saved account and the last typed name stay.
func sign_out() -> void:
	release_party()
	guest = true
	profile_name = ""
	division = 0
	tier = 3
	wp = 0


func create_account(username: String, password: String, question: int, answer: String, custom_question: String = "") -> String:
	var draft := _draft_row(username, password, question, answer, custom_question)
	if str(draft.get("error", "")) != "":
		return str(draft.get("error", ""))
	var row: Dictionary = draft.get("row", {})
	_accounts.append(row)
	_save()
	_adopt(row)
	return ""


func _draft_row(username: String, password: String, question: int, answer: String, custom_question: String) -> Dictionary:
	var cleaned := _clean_name(username)
	var name_error := _validate_name(cleaned)
	if name_error != "":
		return {"error": name_error}
	if _name_key(cleaned) == "guest" or _find(cleaned) >= 0:
		return {"error": "That username is already in use."}
	var pass_error := _validate_password(password)
	if pass_error != "":
		return {"error": pass_error}
	var written := custom_question.strip_edges()
	var stored_question := question
	if question == QUESTIONS.size() or written != "":
		if written.length() < 3 or written.length() > 80:
			return {"error": "Write a recovery question, 3 to 80 characters."}
		stored_question = QUESTIONS.size()
	elif question < 0 or question >= QUESTIONS.size():
		return {"error": "Pick a recovery question."}
	var recovered := answer.strip_edges()
	if recovered.length() < 2:
		return {"error": "Enter a recovery key."}
	var question_text := ""
	if stored_question == QUESTIONS.size():
		question_text = written
	return {"error": "", "row": {
		"username": cleaned,
		"password": _hash(password),
		"question": stored_question,
		"question_text": question_text,
		"answer": _hash(recovered.to_lower()),
		"division": 0,
		"tier": 3,
		"wp": 0,
		"rank_at": float(Time.get_unix_time_from_system()),
	}}


func login(username: String, password: String) -> String:
	var index := _find(username)
	if index < 0:
		return "Those details did not match an account."
	var row: Dictionary = _accounts[index]
	if str(row.get("password", "")) != _hash(password):
		return "Those details did not match an account."
	_adopt(row)
	return ""


# The other browser does not have this save. Ask the relay, and keep asking
# briefly so the browser that created the account can register it.
func login_live(username: String, password: String) -> String:
	var cleaned := _clean_name(username)
	if _find(cleaned) >= 0:
		return login(cleaned, password)
	if not OS.has_feature("web"):
		return login(cleaned, password)
	var hashed := _hash(password)
	var until := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < until:
		if not relay_is_open():
			await get_tree().process_frame
			continue
		var reply := await _account_call("login", {"name": cleaned, "password": hashed}, 2.0)
		var account = reply.get("account", {})
		if bool(reply.get("ok", false)) and typeof(account) == TYPE_DICTIONARY:
			if _name_key(str(account.get("username", ""))) == _name_key(cleaned):
				_remember_account(account)
				_adopt(account)
				return ""
		var left := until - Time.get_ticks_msec()
		if left <= 0:
			break
		await get_tree().create_timer(minf(0.45, float(left) / 1000.0)).timeout
	return "Those details did not match an account."


func create_live(username: String, password: String, question: int, answer: String, custom_question: String = "") -> String:
	if not OS.has_feature("web"):
		return create_account(username, password, question, answer, custom_question)
	var draft := _draft_row(username, password, question, answer, custom_question)
	if str(draft.get("error", "")) != "":
		return str(draft.get("error", ""))
	var row: Dictionary = draft.get("row", {})
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until and not relay_is_open():
		await get_tree().process_frame
	if not relay_is_open():
		return "Could not reach the account server."
	var reply := await _account_call("create", {
		"name": str(row.get("username", "")),
		"password": str(row.get("password", "")),
		"question": int(row.get("question", 0)),
		"question_text": str(row.get("question_text", "")),
		"answer": str(row.get("answer", "")),
		"division": int(row.get("division", 0)),
		"tier": int(row.get("tier", 3)),
		"wp": int(row.get("wp", 0)),
		"rank_at": float(row.get("rank_at", 0.0)),
	}, 6.0)
	if not bool(reply.get("ok", false)):
		var reason := str(reply.get("error", ""))
		if reason == "":
			reason = "Could not reach the account server."
		return reason
	_remember_account(row)
	_adopt(row)
	return ""


func reset_live(username: String, question: int, answer: String, new_password: String, custom_question: String = "") -> String:
	var cleaned := _clean_name(username)
	if _find(cleaned) >= 0:
		var problem := reset_password(cleaned, question, answer, new_password, custom_question)
		if problem != "":
			return problem
		if OS.has_feature("web") and relay_is_open():
			var saved: Dictionary = {}
			var held = _accounts[_find(cleaned)]
			if typeof(held) == TYPE_DICTIONARY:
				saved = held
			var reply := await _account_call("reset", _reset_fields(cleaned, question, answer, new_password, custom_question), 6.0)
			if not bool(reply.get("ok", false)) and bool(reply.get("missing", false)):
				_relay_send(JSON.stringify({"t": "account", "op": "ensure", "id": "local", "rows": [_account_wire(saved)]}))
		return ""
	if not OS.has_feature("web"):
		return reset_password(cleaned, question, answer, new_password, custom_question)
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until and not relay_is_open():
		await get_tree().process_frame
	if not relay_is_open():
		return "Could not reach the account server."
	var reply := await _account_call("reset", _reset_fields(cleaned, question, answer, new_password, custom_question), 6.0)
	if not bool(reply.get("ok", false)):
		var reason := str(reply.get("error", ""))
		if reason == "":
			reason = "Those details did not match an account."
		return reason
	var account = reply.get("account", {})
	if typeof(account) != TYPE_DICTIONARY:
		return "Could not reach the account server."
	_remember_account(account)
	_adopt(account)
	return ""


func lookup_recovery(username: String) -> Dictionary:
	var info := recovery_prompt(username)
	if bool(info.get("found", false)) or not OS.has_feature("web"):
		return info
	var until := Time.get_ticks_msec() + 4000
	while Time.get_ticks_msec() < until and not relay_is_open():
		await get_tree().process_frame
	if not relay_is_open():
		return info
	var reply := await _account_call("prompt", {"name": _clean_name(username)}, 3.0)
	if not bool(reply.get("found", false)):
		return info
	var stored := int(reply.get("question", 0))
	var written := str(reply.get("question_text", "")).strip_edges()
	if written != "" or stored == QUESTIONS.size():
		return {"found": true, "custom": true, "question": QUESTIONS.size(), "text": written}
	if stored < 0 or stored >= QUESTIONS.size():
		stored = 0
	return {"found": true, "custom": false, "question": stored, "text": QUESTIONS[stored]}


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
	row["rank_at"] = float(Time.get_unix_time_from_system())
	_accounts[index] = row
	_save()
	_adopt(row)
	_push_rank(row)
	return {"delta": applied, "bonus": extra, "rank": rank_text()}


func leaderboard(filter: String) -> Array:
	var needle := filter.strip_edges().to_lower()
	var rows: Array = []
	var seen := {}
	for row in _accounts:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var uname := str(row.get("username", ""))
		var key := _name_key(uname)
		if key == "" or seen.has(key):
			continue
		if needle != "" and not uname.to_lower().contains(needle):
			continue
		seen[key] = rows.size()
		rows.append({
			"username": uname,
			"division": int(row.get("division", 0)),
			"tier": int(row.get("tier", 3)),
			"wp": int(row.get("wp", 0)),
			"rank_at": float(row.get("rank_at", 0.0)),
		})
	for board_key in _board.keys():
		if seen.has(board_key):
			var held: Dictionary = rows[seen[board_key]]
			var listed_at := float(held.get("rank_at", 0.0))
			var board_row = _board[board_key]
			if typeof(board_row) != TYPE_DICTIONARY or float(board_row.get("at", 0.0)) <= listed_at:
				continue
			held["division"] = int(board_row.get("division", 0))
			held["tier"] = int(board_row.get("tier", 3))
			held["wp"] = int(board_row.get("wp", 0))
			held["rank_at"] = float(board_row.get("at", 0.0))
			rows[seen[board_key]] = held
			continue
		var remote = _board[board_key]
		if typeof(remote) != TYPE_DICTIONARY:
			continue
		var remote_name := str(remote.get("name", ""))
		if needle != "" and not remote_name.to_lower().contains(needle):
			continue
		seen[board_key] = rows.size()
		rows.append({
			"username": remote_name,
			"division": int(remote.get("division", 0)),
			"tier": int(remote.get("tier", 3)),
			"wp": int(remote.get("wp", 0)),
			"rank_at": float(remote.get("at", 0.0)),
		})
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
	if index >= 0:
		var row: Dictionary = _accounts[index]
		return str(row.get("username", ""))
	return _present_name(username)


func send_invite(target: String) -> String:
	if not has_profile():
		return "Log in to invite a friend."
	_reload_shared()
	var cleaned := canonical_name(target)
	if cleaned == "":
		return "No player uses that name."
	if _name_key(cleaned) == _name_key(profile_name):
		return "That name is you."
	for row in _invites:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var same_to: bool = _name_key(str(row.get("to", ""))) == _name_key(cleaned)
		var same_from: bool = _name_key(str(row.get("from", ""))) == _name_key(profile_name)
		if same_to and same_from:
			return "That invite is already waiting."
	_invites.append({"to": cleaned, "from": profile_name})
	_save_invites()
	announce("invite")
	return ""


func invites_for_me() -> PackedStringArray:
	var listed := PackedStringArray()
	if not has_profile():
		return listed
	var mine := _name_key(profile_name)
	for row in _invites:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		if _name_key(str(row.get("to", ""))) != mine:
			continue
		listed.append(str(row.get("from", "")))
	return listed


func drop_invite(from_name: String) -> void:
	if not has_profile():
		return
	var mine := _name_key(profile_name)
	var sender := _name_key(from_name)
	var kept: Array = []
	for row in _invites:
		if typeof(row) != TYPE_DICTIONARY:
			kept.append(row)
			continue
		var to_me: bool = _name_key(str(row.get("to", ""))) == mine
		var from_them: bool = _name_key(str(row.get("from", ""))) == sender
		if to_me and from_them:
			_invite_drop[_invite_pair(str(row.get("from", "")), str(row.get("to", "")))] = true
			continue
		kept.append(row)
	_invites = kept
	_save_invites()
	announce("invite")


func _load_invites() -> void:
	_invites = []
	var parsed: Array = _read_invite_rows()
	var kept: Array = []
	var seen := {}
	var changed := false
	for row in parsed:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var to_name := _clean_name(str(row.get("to", "")))
		var from_name := _clean_name(str(row.get("from", "")))
		if to_name == "" or from_name == "":
			changed = true
			continue
		var canon_to := canonical_name(to_name)
		var canon_from := canonical_name(from_name)
		if canon_to != "":
			to_name = canon_to
		if canon_from != "":
			from_name = canon_from
		var pair := _name_key(from_name) + "\n" + _name_key(to_name)
		if seen.has(pair):
			changed = true
			continue
		seen[pair] = true
		if str(row.get("to", "")) != to_name or str(row.get("from", "")) != from_name:
			changed = true
		kept.append({"to": to_name, "from": from_name})
	_invites = kept
	if changed:
		_save_invites()


func _save_invites() -> void:
	var merged := _union_invites(_read_invite_rows(), _invites)
	var kept: Array = []
	for row in merged:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var pair := _invite_pair(str(row.get("from", "")), str(row.get("to", "")))
		if _invite_drop.has(pair):
			continue
		kept.append(row)
	_invites = kept
	var payload := JSON.stringify(_invites)
	web_write(WEB_INVITES, payload)
	var file := FileAccess.open(INVITE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(payload)
	file.close()
	flush_storage()


func poll_menu(delta: float) -> bool:
	_menu_wait -= delta
	if _menu_wait > 0.0:
		return false
	_menu_wait = 0.4
	if OS.has_feature("web"):
		_request_userfs_pull()
	var before := _share_stamp
	_reload_shared()
	return _share_stamp != before


func flush_storage() -> void:
	if not OS.has_feature("web"):
		return
	JavaScriptBridge.eval("""
		(function () {
			try {
				if (typeof FS !== 'undefined' && FS.syncfs) {
					FS.syncfs(false, function () {
						window.__shiftrig_fs = (window.__shiftrig_fs || 0) + 1;
					});
				}
			} catch (e) {}
		})();
	""")


func _request_userfs_pull() -> void:
	JavaScriptBridge.eval("""
		(function () {
			try {
				if (typeof FS !== 'undefined' && FS.syncfs) {
					FS.syncfs(true, function () {
						window.__shiftrig_fs = (window.__shiftrig_fs || 0) + 1;
					});
				}
			} catch (e) {}
		})();
	""")


func _reload_shared() -> void:
	var disk := _read_account_rows()
	var merged := _union_accounts(_accounts, disk)
	var merged_stamp := _account_stamp(merged)
	var disk_stamp := _account_stamp(disk)
	_accounts = merged
	if merged_stamp != disk_stamp:
		_save()
	elif OS.has_feature("web") and merged_stamp != _account_stamp(_read_account_web()):
		_save()
	_load_invites()
	if OS.has_feature("web") and web_read(WEB_INVITES) == "":
		_save_invites()
	_share_stamp = "%s|%s" % [merged_stamp, _invite_fingerprint()]


func _account_stamp(rows: Array) -> String:
	var parts := PackedStringArray()
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		parts.append(_name_key(str(row.get("username", ""))))
	parts.sort()
	return "|".join(parts)


func web_read(key: String) -> String:
	if not OS.has_feature("web") or key == "":
		return ""
	var value = JavaScriptBridge.eval("localStorage.getItem('" + key + "') || ''", true)
	if value == null:
		return ""
	return str(value)


func web_write(key: String, text: String) -> void:
	if not OS.has_feature("web") or key == "":
		return
	var literal := "'" + text.replace("\\", "\\\\").replace("'", "\\'").replace("\r", "").replace("\n", "\\n") + "'"
	JavaScriptBridge.eval("try{localStorage.setItem('" + key + "'," + literal + ");}catch(e){}", true)
	if _relay_quiet:
		return
	if key != WEB_QUEUES and key != WEB_PARTY and key != WEB_INVITES:
		return
	_relay_send(JSON.stringify({
		"t": "doc",
		"key": key,
		"b": text,
		"from": _relay_identity(),
	}))


func party_leader_name() -> String:
	return _party_leader


func i_lead_party() -> bool:
	return _party_leader != "" and _name_key(_party_leader) == _name_key(profile_name)


func in_party() -> bool:
	if not has_profile():
		return false
	if i_lead_party():
		return true
	return _list_has_name(_party_members, profile_name)


func party_roster() -> Array:
	return _party_members.duplicate()


func refresh_party() -> void:
	_reload_party()


func join_party(leader_name: String) -> String:
	if not has_profile():
		return "Log in to join a party."
	_reload_shared()
	var lead := canonical_name(leader_name)
	if lead == "":
		lead = _clean_name(leader_name)
	if lead == "":
		return "No player uses that name."
	_reload_party()
	if _party_leader == "" or _name_key(_party_leader) != _name_key(lead):
		_party_leader = lead
		_party_members = [lead]
	if not _list_has_name(_party_members, profile_name):
		_party_members.append(profile_name)
	_save_party()
	announce("party")
	return "Joined %s's party. They start the match." % _party_leader


func leave_party() -> void:
	release_party()


# One person left a live match. The others keep the lobby. A leaving leader
# hands it to the next name instead of clearing the whole party.
func boot_party_member(raw_name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var who := _clean_name(raw_name)
	if who == "":
		return
	var disk := _read_party()
	var leader := _clean_name(str(disk.get("leader", "")))
	var members := _party_name_list(disk.get("members", []))
	var listed := _list_has_name(members, who)
	var leading := leader != "" and _name_key(leader) == _name_key(who)
	if not listed and not leading:
		return
	var next_members := _without_name(members, who)
	var next_leader := leader
	if leading:
		next_leader = ""
		if not next_members.is_empty():
			next_leader = str(next_members[0])
	if next_leader == "" or not _list_has_name(next_members, next_leader):
		next_leader = ""
		next_members = []
	var beats := _party_beats(disk, next_members, false)
	if has_profile() and (_name_key(next_leader) == _name_key(profile_name) or _list_has_name(next_members, profile_name)):
		_party_leader = next_leader
		_party_members = next_members.duplicate()
	else:
		_clear_party_local()
	_party_stamp = _party_text()
	if _store_party_disk(next_leader, next_members, beats, next_leader == ""):
		announce("party")
		_menu_dirty = true


func flush_relay() -> void:
	if _relay == null:
		return
	_relay.poll()


# Drop this account from the shared lobby. The leader clears it for everyone.
func release_party() -> void:
	if not has_profile():
		_clear_party_local()
		return
	var disk := _read_party()
	var leader := _clean_name(str(disk.get("leader", "")))
	var members := _party_name_list(disk.get("members", []))
	if _party_leader != "" and leader == "":
		leader = _clean_name(_party_leader)
	for raw in _party_members:
		var who := _clean_name(str(raw))
		if who != "" and not _list_has_name(members, who):
			members.append(who)
	var leading := _name_key(leader) == _name_key(profile_name)
	if leader == "" and i_lead_party():
		leading = true
	var joined := _list_has_name(members, profile_name)
	if not leading and not joined:
		_clear_party_local()
		return
	if leading:
		_clear_party_local()
		_store_party_disk("", [], {}, true)
		announce("party")
		return
	members = _without_name(members, profile_name)
	var beats := _party_beats(disk, members, false)
	if leader == "" or not _list_has_name(members, leader):
		leader = ""
		members = []
		beats = {}
	_clear_party_local()
	_store_party_disk(leader, members, beats, true)
	announce("party")


# The leaving leader names the next player. Everyone else stays in the party.
func hand_party_to(next_name: String) -> void:
	if not has_profile():
		return
	var disk := _read_party()
	var disk_members: Array = []
	var raw_members = disk.get("members", [])
	if raw_members is Array:
		disk_members = raw_members
	var members := _without_name(_union_name_list(disk_members, _party_members), profile_name)
	var next := canonical_name(next_name)
	if next == "":
		next = _clean_name(next_name)
	var leader := ""
	if next == "" or _name_key(next) == _name_key(profile_name):
		if not members.is_empty():
			leader = str(members[0])
	else:
		if not _list_has_name(members, next):
			members.append(next)
		leader = next
	var beats := _party_beats(disk, members, false)
	_clear_party_local()
	_store_party_disk(leader, members, beats, true)
	announce("party")


func consume_menu_dirty() -> bool:
	var on := _menu_dirty
	_menu_dirty = false
	return on


func consume_queue_nudge() -> bool:
	var on := _nudge_queues
	_nudge_queues = false
	return on


func take_pose(who: String) -> Dictionary:
	var row = _poses.get(_name_key(who), {})
	if typeof(row) != TYPE_DICTIONARY or (row as Dictionary).is_empty():
		return {}
	if float(Time.get_unix_time_from_system()) - float(row.get("at", 0.0)) > 2.0:
		return {}
	return row


func pose_at(who: String) -> float:
	var row = _poses.get(_name_key(who), {})
	if typeof(row) != TYPE_DICTIONARY:
		return 0.0
	return float(row.get("at", 0.0))


func service(delta: float) -> void:
	_pose_pull -= delta
	if _pose_pull <= 0.0:
		_pose_pull = 0.1
		# The socket already delivered these. Reading the saved copy as well
		# parses the same document again ten times a second.
		if not relay_is_open():
			_pull_poses()
		_pull_match()
	_party_beat -= delta
	var beat_due := _party_beat <= 0.0
	if beat_due:
		_party_beat = 2.0
	_relay_pump(delta)
	if _accounts_due and relay_is_open():
		_accounts_due = false
		_push_saved_accounts()
	_send_presence(delta)
	_send_board(delta)
	if not OS.has_feature("web"):
		_relay_inbox.clear()
		if beat_due:
			_touch_party_beat()
		return
	_install_bus()
	var pieces: Array[String] = []
	var packed = JavaScriptBridge.eval("(window.__shiftrig_inbox ? window.__shiftrig_inbox.splice(0).join('|~|') : '')", true)
	if packed != null and str(packed) != "":
		for piece in str(packed).split("|~|"):
			if piece != "":
				pieces.append(piece)
	for piece in _relay_inbox:
		if piece != "":
			pieces.append(piece)
	_relay_inbox.clear()
	if pieces.is_empty():
		if beat_due:
			_touch_party_beat()
		return
	var share := false
	for piece in pieces:
		var parsed = JSON.parse_string(piece)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var sender := str(parsed.get("from", ""))
		if sender != "" and sender == _relay_id:
			continue
		if _take_live_message(parsed):
			share = true
	if share:
		var before := _share_stamp
		var party_before := _party_stamp
		_reload_shared()
		_reload_party()
		if _share_stamp != before or _party_stamp != party_before:
			_menu_dirty = true
	# After the party document is applied, so a clear is not overwritten.
	if beat_due:
		_touch_party_beat()


func _take_live_message(parsed: Dictionary) -> bool:
	var kind := str(parsed.get("t", ""))
	if kind == "account":
		var reply_id := str(parsed.get("id", ""))
		if reply_id != "":
			_account_box[reply_id] = parsed
		return false
	if kind == "pose":
		var who := _name_key(str(parsed.get("name", "")))
		if who != "":
			_keep_pose(who, parsed)
		return false
	if kind == "poses":
		_keep_pose_rows(parsed.get("rows", []))
		return false
	if kind == "paint":
		_merge_shape_paint_message(parsed)
		return false
	if kind == "beam":
		if Match.has_method("show_remote_beam"):
			Match.show_remote_beam(parsed)
		return false
	if kind == "clock" or kind == "hit" or kind == "load":
		_merge_match_message(parsed)
		return false
	if kind == "doc":
		_apply_remote_doc(str(parsed.get("key", "")), str(parsed.get("b", "")))
		return false
	if kind == "names":
		_note_names(parsed.get("names", []), parsed)
		return false
	if kind == "board":
		_merge_board(parsed.get("rows", []))
		return false
	if kind == "storage" and str(parsed.get("key", "")) == WEB_SHAPE_PAINTS:
		_pull_shape_paints()
		return false
	if kind == "storage" and str(parsed.get("key", "")) == WEB_MATCH:
		_pull_match()
		return false
	if kind == "queue" or kind == "party" or str(parsed.get("key", "")) == WEB_QUEUES or str(parsed.get("key", "")) == WEB_PARTY:
		_nudge_queues = true
	return true


func _apply_remote_doc(key: String, body: String) -> void:
	if body == "" or (key != WEB_QUEUES and key != WEB_PARTY and key != WEB_INVITES):
		return
	if key == WEB_PARTY and not _incoming_party_applies(body):
		return
	if key == WEB_QUEUES:
		if Match.has_method("absorb_queue_document"):
			body = str(Match.absorb_queue_document(body))
		if body == "":
			return
	if web_read(key) == body:
		if key == WEB_QUEUES:
			_nudge_queues = true
		return
	_relay_quiet = true
	web_write(key, body)
	_relay_quiet = false
	if key == WEB_PARTY:
		_reload_party()
		_menu_dirty = true
	elif key == WEB_INVITES:
		_load_invites()
		_menu_dirty = true
	elif key == WEB_QUEUES:
		_nudge_queues = true


func _party_mentions_me(body: String) -> bool:
	if not has_profile():
		return false
	var parsed = JSON.parse_string(body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	if _name_key(str(parsed.get("leader", ""))) == _name_key(profile_name):
		return true
	var members = parsed.get("members", [])
	return members is Array and _list_has_name(members, profile_name)


# Everyone shares one party slot. seq is the party generation. A clear
# starts a new one, so a heartbeat of the old roster cannot bring it back.
func _incoming_party_applies(body: String) -> bool:
	var parsed = JSON.parse_string(body)
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	var disk := _read_party()
	var incoming_seq := int(parsed.get("seq", 0))
	var local_seq := int(disk.get("seq", 0))
	if incoming_seq > local_seq:
		return true
	if incoming_seq < local_seq:
		return false
	var incoming_rev := int(parsed.get("rev", 0))
	var local_rev := int(disk.get("rev", 0))
	if incoming_rev < local_rev:
		return false
	if _party_mentions_me(body):
		return true
	if not in_party():
		return false
	return incoming_rev >= local_rev


func _note_names(raw, parsed: Dictionary = {}) -> void:
	if not (raw is Array):
		return
	var now := float(Time.get_unix_time_from_system())
	var ranked := parsed.has("division")
	for item in raw:
		var cleaned := _clean_name(str(item))
		var key := _name_key(cleaned)
		if key == "" or key == "guest":
			continue
		var prior = _remote_names.get(key, {})
		var row := {"name": cleaned, "at": now}
		if ranked:
			row["ranked"] = true
			row["division"] = int(parsed.get("division", 0))
			row["tier"] = int(parsed.get("tier", 3))
			row["wp"] = int(parsed.get("wp", 0))
		elif typeof(prior) == TYPE_DICTIONARY and bool(prior.get("ranked", false)):
			row["ranked"] = true
			row["division"] = int(prior.get("division", 0))
			row["tier"] = int(prior.get("tier", 3))
			row["wp"] = int(prior.get("wp", 0))
		_remote_names[key] = row
		var changed := typeof(prior) != TYPE_DICTIONARY
		if not changed:
			changed = str(prior.get("name", "")) != cleaned or bool(prior.get("ranked", false)) != bool(row.get("ranked", false)) or int(prior.get("division", -1)) != int(row.get("division", -1)) or int(prior.get("tier", -1)) != int(row.get("tier", -1)) or int(prior.get("wp", -1)) != int(row.get("wp", -1))
		if changed:
			_menu_dirty = true


func _present_name(raw: String) -> String:
	var row = _remote_names.get(_name_key(raw), {})
	if typeof(row) != TYPE_DICTIONARY:
		return ""
	if float(Time.get_unix_time_from_system()) - float(row.get("at", 0.0)) > 30.0:
		return ""
	return str(row.get("name", ""))


func _load_board() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var text := ""
	if OS.has_feature("web"):
		text = web_read(WEB_BOARD)
	if text == "":
		if FileAccess.file_exists(BOARD_PATH):
			var file := FileAccess.open(BOARD_PATH, FileAccess.READ)
			if file != null:
				text = file.get_as_text()
				file.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY:
		_merge_board(parsed.get("rows", []))
	if _fold_local_board():
		_store_board()


func _fold_local_board() -> bool:
	var changed := false
	for row in _accounts:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var cleaned := _clean_name(str(row.get("username", "")))
		var key := _name_key(cleaned)
		if key == "" or key == "guest":
			continue
		var at := float(row.get("rank_at", 0.0))
		var prior = _board.get(key, {})
		if typeof(prior) == TYPE_DICTIONARY and float(prior.get("at", 0.0)) > at:
			continue
		var next := {
			"name": cleaned,
			"division": int(row.get("division", 0)),
			"tier": int(row.get("tier", 3)),
			"wp": int(row.get("wp", 0)),
			"at": at,
		}
		if typeof(prior) == TYPE_DICTIONARY and str(prior.get("name", "")) == cleaned and int(prior.get("division", -1)) == int(next.division) and int(prior.get("tier", -1)) == int(next.tier) and int(prior.get("wp", -1)) == int(next.wp) and float(prior.get("at", -1.0)) == at:
			continue
		_board[key] = next
		changed = true
	return changed


func _merge_board(raw) -> void:
	if not (raw is Array):
		return
	var changed := false
	for item in raw:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var cleaned := _clean_name(str(item.get("name", "")))
		var key := _name_key(cleaned)
		if key == "" or key == "guest":
			continue
		var at := float(item.get("at", 0.0))
		var prior = _board.get(key, {})
		if typeof(prior) == TYPE_DICTIONARY and float(prior.get("at", 0.0)) > at:
			continue
		var next := {
			"name": cleaned,
			"division": int(item.get("division", 0)),
			"tier": int(item.get("tier", 3)),
			"wp": int(item.get("wp", 0)),
			"at": at,
		}
		if typeof(prior) == TYPE_DICTIONARY and str(prior.get("name", "")) == cleaned and int(prior.get("division", -1)) == int(next.division) and int(prior.get("tier", -1)) == int(next.tier) and int(prior.get("wp", -1)) == int(next.wp) and float(prior.get("at", -1.0)) == at:
			continue
		_board[key] = next
		changed = true
	if not changed:
		return
	_menu_dirty = true
	_store_board()


func _store_board() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var rows: Array = []
	for key in _board.keys():
		var row = _board[key]
		if typeof(row) == TYPE_DICTIONARY:
			rows.append(row)
	var text := JSON.stringify({"rows": rows})
	web_write(WEB_BOARD, text)
	var file := FileAccess.open(BOARD_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()
	flush_storage()


func _send_board(delta: float) -> void:
	if not OS.has_feature("web") or RELAY_URL == "":
		return
	_board_send -= delta
	if _board_send > 0.0:
		return
	_board_send = 5.0
	if _fold_local_board():
		_store_board()
	var rows: Array = []
	for key in _board.keys():
		var row = _board[key]
		if typeof(row) == TYPE_DICTIONARY:
			rows.append(row)
	if rows.is_empty():
		return
	_relay_send(JSON.stringify({
		"t": "board",
		"rows": rows,
		"from": _relay_identity(),
	}))


func _send_presence(delta: float) -> void:
	if not OS.has_feature("web") or RELAY_URL == "" or guest or profile_name == "":
		return
	_name_send -= delta
	if _name_send > 0.0:
		return
	_name_send = 2.0
	_relay_send(JSON.stringify({
		"t": "names",
		"names": [profile_name],
		"division": division,
		"tier": tier,
		"wp": wp,
		"from": _relay_identity(),
	}))


func relay_is_open() -> bool:
	return _relay != null and _relay.get_ready_state() == WebSocketPeer.STATE_OPEN


func _relay_identity() -> String:
	if _relay_id == "":
		_relay_id = "%d-%d" % [int(Time.get_unix_time_from_system() * 1000.0), randi()]
	return _relay_id


func _relay_pump(delta: float) -> void:
	if not OS.has_feature("web") or RELAY_URL == "":
		return
	if _relay == null:
		if _relay_wait > 0.0:
			_relay_wait = maxf(_relay_wait - delta, 0.0)
			return
		_relay = WebSocketPeer.new()
		_relay.inbound_buffer_size = 8388608
		_relay.outbound_buffer_size = 8388608
		if _relay.connect_to_url(RELAY_URL) != OK:
			_relay = null
			_relay_wait = 2.0
			return
	_relay.poll()
	var state := _relay.get_ready_state()
	if state == WebSocketPeer.STATE_CLOSED:
		_relay = null
		_relay_wait = 2.0
		_relay_seen_open = false
		return
	if state != WebSocketPeer.STATE_OPEN:
		return
	if not _relay_seen_open:
		_relay_seen_open = true
		_accounts_due = true
	while _relay.get_available_packet_count() > 0:
		_relay_inbox.append(_relay.get_packet().get_string_from_utf8())


func _relay_send(payload: String) -> void:
	if not OS.has_feature("web") or RELAY_URL == "" or payload == "" or _relay == null:
		return
	if _relay.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_relay.put_packet(payload.to_utf8_buffer())


func announce(kind: String) -> void:
	if not OS.has_feature("web") or kind == "":
		return
	_install_bus()
	_post_bus(JSON.stringify({"t": kind}))


func announce_pose(who: String, pos: Vector3, quat: Quaternion, build: Array = [], shell: Array = []) -> void:
	var row := stage_pose(who, pos, quat, build, shell, true)
	if row.is_empty():
		return
	var key := _name_key(who)
	_write_pose(key, row)
	if not OS.has_feature("web"):
		return
	_install_bus()
	_post_bus(JSON.stringify(row))


# Holds a pose in memory. flush_poses writes every staged pose once.
func stage_pose(who: String, pos: Vector3, quat: Quaternion, build: Array = [], shell: Array = [], with_body: bool = true) -> Dictionary:
	if who == "":
		return {}
	var key := _name_key(who)
	if key == "":
		return {}
	var row := {
		"t": "pose",
		"name": who,
		"x": pos.x,
		"y": pos.y,
		"z": pos.z,
		"qx": quat.x,
		"qy": quat.y,
		"qz": quat.z,
		"qw": quat.w,
		"at": float(Time.get_unix_time_from_system()),
	}
	if with_body:
		row["build"] = build
		row["build_id"] = str(JSON.stringify(build).hash())
		row["shell"] = shell
		row["shell_id"] = str(JSON.stringify(shell).hash())
	_poses[key] = row
	return row


# One write and one bus message for the player plus every bot.
func flush_poses(rows: Array) -> void:
	if DisplayServer.get_name() == "headless" or rows.is_empty():
		return
	if not relay_is_open():
		_flush_pose_store()
	if not OS.has_feature("web"):
		return
	_install_bus()
	_post_bus(JSON.stringify({"t": "poses", "rows": rows}))


func _keep_pose_rows(raw) -> void:
	if not (raw is Array):
		return
	for row in raw:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var who := _name_key(str(row.get("name", "")))
		if who == "":
			continue
		_keep_pose(who, row)


# One match record shared by the live browsers. Phase, hits, and loadouts
# stay out of the pose row so a shot does not ride along with the picture data.
func open_match(round_id: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_match_round = round_id
	_match_clock = {"round": round_id, "at": float(Time.get_unix_time_from_system())}
	_match_hits = {}
	_match_loads = {}
	_store_match()


func close_match() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_match_round = ""
	_match_clock = {}
	_match_hits = {}
	_match_loads = {}
	_store_match()


func post_clock(row: Dictionary) -> void:
	_post_match_row(row, "clock")


func post_hit(row: Dictionary) -> void:
	_post_match_row(row, "hit")


# A shot flash. It is not stored with the match, and it does not deal damage.
func post_beam(row: Dictionary) -> void:
	if DisplayServer.get_name() == "headless" or not OS.has_feature("web"):
		return
	row["t"] = "beam"
	_install_bus()
	_post_bus(JSON.stringify(row))


func post_load(row: Dictionary) -> void:
	_post_match_row(row, "load")


func match_clock() -> Dictionary:
	return _match_clock


func match_hits() -> Dictionary:
	return _match_hits


func match_loads() -> Dictionary:
	return _match_loads


func _post_match_row(row: Dictionary, kind: String) -> void:
	if DisplayServer.get_name() == "headless" or kind == "":
		return
	row["t"] = kind
	_merge_match_message(row)
	_write_match()
	if not OS.has_feature("web"):
		return
	_install_bus()
	_post_bus(JSON.stringify(row))


func _merge_match_message(row: Dictionary) -> void:
	var kind := str(row.get("t", ""))
	if kind == "clock":
		_keep_clock(row)
	elif kind == "hit":
		_keep_hit(row)
	elif kind == "load":
		_keep_load(row)


func _keep_clock(row: Dictionary) -> void:
	var round_id := str(row.get("round", ""))
	if round_id != "" and _match_round != "" and int(round_id) < int(_match_round):
		return
	var at := float(row.get("at", 0.0))
	if round_id != "" and round_id != _match_round:
		_match_round = round_id
		_drop_foreign_hits()
		_match_loads = {}
	if at < float(_match_clock.get("at", 0.0)) and str(_match_clock.get("round", "")) == _match_round:
		return
	_match_clock = row


func _keep_hit(row: Dictionary) -> void:
	var id := str(row.get("id", ""))
	if id == "" or _match_hits.has(id):
		return
	var hit_round := str(row.get("round", ""))
	if hit_round != "" and _match_round != "":
		var hit_id := int(hit_round)
		var have_id := int(_match_round)
		if hit_id < have_id:
			return
		if hit_id > have_id:
			_match_round = hit_round
			_drop_foreign_hits()
			_match_loads = {}
	_match_hits[id] = row


func _keep_load(row: Dictionary) -> void:
	var name := str(row.get("n", "")).strip_edges().to_lower()
	if name == "":
		return
	var at := float(row.get("at", 0.0))
	var prior = _match_loads.get(name, {})
	if typeof(prior) == TYPE_DICTIONARY and float(prior.get("at", 0.0)) > at:
		return
	_match_loads[name] = row


func _drop_foreign_hits() -> void:
	if _match_round == "":
		return
	var keep := {}
	for id in _match_hits.keys():
		var row = _match_hits[id]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var hit_round := str(row.get("round", ""))
		if hit_round == "" or hit_round == _match_round:
			keep[str(id)] = row
	_match_hits = keep


func _pull_match() -> void:
	var disk := _read_match()
	if disk.is_empty():
		return
	var clock = disk.get("clock", {})
	if typeof(clock) == TYPE_DICTIONARY and not (clock as Dictionary).is_empty():
		_keep_clock(clock)
	var hits = disk.get("hits", {})
	if typeof(hits) == TYPE_DICTIONARY:
		for id in (hits as Dictionary).keys():
			var row = (hits as Dictionary)[id]
			if typeof(row) == TYPE_DICTIONARY:
				_keep_hit(row)
	var loads = disk.get("loads", {})
	if typeof(loads) == TYPE_DICTIONARY:
		for key in (loads as Dictionary).keys():
			var row = (loads as Dictionary)[key]
			if typeof(row) == TYPE_DICTIONARY:
				_keep_load(row)


func _write_match() -> void:
	var disk := _read_match()
	if not disk.is_empty():
		var clock = disk.get("clock", {})
		if typeof(clock) == TYPE_DICTIONARY and not (clock as Dictionary).is_empty():
			_keep_clock(clock)
		var hits = disk.get("hits", {})
		if typeof(hits) == TYPE_DICTIONARY:
			for id in (hits as Dictionary).keys():
				var row = (hits as Dictionary)[id]
				if typeof(row) == TYPE_DICTIONARY:
					_keep_hit(row)
		var loads = disk.get("loads", {})
		if typeof(loads) == TYPE_DICTIONARY:
			for key in (loads as Dictionary).keys():
				var row = (loads as Dictionary)[key]
				if typeof(row) == TYPE_DICTIONARY:
					_keep_load(row)
	_trim_match_hits()
	_store_match()


func _store_match() -> void:
	var payload := {
		"round": _match_round,
		"clock": _match_clock,
		"hits": _match_hits,
		"loads": _match_loads,
	}
	var text := JSON.stringify(payload)
	if OS.has_feature("web"):
		web_write(WEB_MATCH, text)
		return
	var file := FileAccess.open(MATCH_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(text)
	file.close()


func _read_match() -> Dictionary:
	var text := ""
	if OS.has_feature("web"):
		text = web_read(WEB_MATCH)
	elif FileAccess.file_exists(MATCH_PATH):
		var file := FileAccess.open(MATCH_PATH, FileAccess.READ)
		if file != null:
			text = file.get_as_text()
			file.close()
	if text == "":
		return {}
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


func _trim_match_hits() -> void:
	while _match_hits.size() > 64:
		var oldest := ""
		var oldest_at := 0.0
		var found := false
		for id in _match_hits.keys():
			var row = _match_hits[id]
			var at := 0.0
			if typeof(row) == TYPE_DICTIONARY:
				at = float(row.get("at", 0.0))
			if not found or at < oldest_at:
				oldest = str(id)
				oldest_at = at
				found = true
		if oldest == "":
			return
		_match_hits.erase(oldest)


func _keep_pose(key: String, row: Dictionary) -> void:
	var prior = _poses.get(key, {})
	if typeof(prior) == TYPE_DICTIONARY and float(prior.get("at", 0.0)) > float(row.get("at", 0.0)):
		return
	_poses[key] = row


func _pull_poses() -> void:
	var stored := _read_pose_store()
	for key in stored.keys():
		var row = stored[key]
		if typeof(row) == TYPE_DICTIONARY:
			_keep_pose(str(key), row)


func _write_pose(key: String, row: Dictionary) -> void:
	var stored := _read_pose_store()
	stored[key] = row
	_overlay_memory_poses(stored)
	_store_fresh_poses(stored)


func _flush_pose_store() -> void:
	var stored := _read_pose_store()
	_overlay_memory_poses(stored)
	_store_fresh_poses(stored)


func _overlay_memory_poses(stored: Dictionary) -> void:
	for key in _poses.keys():
		var mem = _poses[key]
		if typeof(mem) != TYPE_DICTIONARY:
			continue
		var disk = stored.get(key, {})
		var mem_at := float(mem.get("at", 0.0))
		var disk_at := 0.0
		if typeof(disk) == TYPE_DICTIONARY:
			disk_at = float(disk.get("at", 0.0))
		if typeof(disk) != TYPE_DICTIONARY or mem_at >= disk_at:
			stored[str(key)] = mem


func _store_fresh_poses(stored: Dictionary) -> void:
	var now := float(Time.get_unix_time_from_system())
	var fresh := {}
	for item in stored.keys():
		var other = stored[item]
		if typeof(other) != TYPE_DICTIONARY:
			continue
		if now - float(other.get("at", 0.0)) > 5.0:
			continue
		fresh[str(item)] = other
	var payload := JSON.stringify(fresh)
	if OS.has_feature("web"):
		web_write(WEB_POSES, payload)
		return
	var file := FileAccess.open(POSE_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(payload)
	file.close()


func _read_pose_store() -> Dictionary:
	var text := ""
	if OS.has_feature("web"):
		text = web_read(WEB_POSES)
	elif FileAccess.file_exists(POSE_PATH):
		var file := FileAccess.open(POSE_PATH, FileAccess.READ)
		if file != null:
			text = file.get_as_text()
			file.close()
	if text == "":
		return {}
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


# Shape paint is a PNG per piece. It stays out of the pose row so a brush
# stroke does not write a picture into the position channel ten times a second.
# The bytes live once at img|hash. Piece and shell rows store the hash only.
func share_shape_paints(who: String, slots: Array, keep: Array) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if who == "" or slots.is_empty():
		return
	var owner := _name_key(who)
	if owner == "":
		return
	var stored := _read_shape_paints()
	for key in _shape_paints.keys():
		var mem = _shape_paints[key]
		if typeof(mem) != TYPE_DICTIONARY:
			continue
		var disk = stored.get(key, {})
		if typeof(disk) != TYPE_DICTIONARY or float(mem.get("at", 0.0)) >= float(disk.get("at", 0.0)):
			stored[key] = mem
	var now := float(Time.get_unix_time_from_system())
	var keep_keys := {}
	for item in keep:
		keep_keys["%s|%d" % [owner, int(item)]] = true
	var stale: Array = []
	for key in stored.keys():
		var text := str(key)
		# Shell rows share this store. A shape sweep must leave owner|shell| keys alone.
		if text.begins_with(owner + "|") and not text.begins_with(owner + "|shell|") and not keep_keys.has(text):
			stale.append(text)
	for key in stale:
		stored.erase(key)
	for slot in slots:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var hash := str(slot.get("h", ""))
		var body := str(slot.get("b", ""))
		var index := int(slot.get("i", -1))
		if hash == "" or body == "" or index < 0:
			continue
		_store_paint_image(stored, hash, body, now)
		stored["%s|%d" % [owner, index]] = {"h": hash, "at": now}
	_trim_shape_paints(stored, 160)
	_shape_paints = stored
	_write_shape_paints(stored)
	if not OS.has_feature("web"):
		return
	_install_bus()
	_post_bus(JSON.stringify({"t": "paint", "name": who, "slots": slots, "at": now}))


func share_shell_paints(who: String, slots: Array, keep: Array) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if who == "" or slots.is_empty():
		return
	var owner := _name_key(who)
	if owner == "":
		return
	var stored := _read_shape_paints()
	for key in _shape_paints.keys():
		var mem = _shape_paints[key]
		if typeof(mem) != TYPE_DICTIONARY:
			continue
		var disk = stored.get(key, {})
		if typeof(disk) != TYPE_DICTIONARY or float(mem.get("at", 0.0)) >= float(disk.get("at", 0.0)):
			stored[key] = mem
	var now := float(Time.get_unix_time_from_system())
	var prefix := owner + "|shell|"
	var keep_keys := {}
	for item in keep:
		keep_keys[prefix + str(item)] = true
	var stale: Array = []
	for key in stored.keys():
		var text := str(key)
		if text.begins_with(prefix) and not keep_keys.has(text):
			stale.append(text)
	for key in stale:
		stored.erase(key)
	for slot in slots:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var path := str(slot.get("k", ""))
		var hash := str(slot.get("h", ""))
		var body := str(slot.get("b", ""))
		if path == "" or hash == "" or body == "":
			continue
		_store_paint_image(stored, hash, body, now)
		stored[prefix + path] = {"h": hash, "at": now}
	_trim_shape_paints(stored, 160)
	_shape_paints = stored
	_write_shape_paints(stored)
	if not OS.has_feature("web"):
		return
	_install_bus()
	_post_bus(JSON.stringify({"t": "paint", "name": who, "slots": slots, "at": now}))


func take_shape_paint(who: String, index: int, hash: String) -> PackedByteArray:
	if hash == "":
		return PackedByteArray()
	var found := _shape_paint_bytes(who, index, hash)
	if not found.is_empty():
		return found
	_pull_shape_paints()
	return _shape_paint_bytes(who, index, hash)


func _shape_paint_bytes(who: String, index: int, hash: String) -> PackedByteArray:
	return _paint_bytes_at("%s|%d" % [_name_key(who), index], hash)


func take_shell_paint(who: String, path: String, hash: String) -> PackedByteArray:
	if path == "" or hash == "":
		return PackedByteArray()
	var key := "%s|shell|%s" % [_name_key(who), path]
	var found := _paint_bytes_at(key, hash)
	if not found.is_empty():
		return found
	_pull_shape_paints()
	return _paint_bytes_at(key, hash)


func _paint_bytes_at(key: String, hash: String) -> PackedByteArray:
	var row = _shape_paints.get(key, {})
	if typeof(row) != TYPE_DICTIONARY:
		return PackedByteArray()
	if str((row as Dictionary).get("h", "")) != hash:
		return PackedByteArray()
	var body := str((row as Dictionary).get("b", ""))
	if body == "":
		var image = _shape_paints.get("img|" + hash, {})
		if typeof(image) == TYPE_DICTIONARY:
			body = str(image.get("b", ""))
	if body == "":
		return PackedByteArray()
	return Marshalls.base64_to_raw(body)


func _merge_shape_paint_message(row: Dictionary) -> void:
	var who := str(row.get("name", ""))
	var slots = row.get("slots", [])
	if who == "" or not (slots is Array):
		return
	var now := float(row.get("at", Time.get_unix_time_from_system()))
	for slot in slots:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var hash := str(slot.get("h", ""))
		var body := str(slot.get("b", ""))
		var path := str(slot.get("k", ""))
		var index := int(slot.get("i", -1))
		if hash == "" or body == "":
			continue
		var key := ""
		if path != "":
			key = "%s|shell|%s" % [_name_key(who), path]
		elif index >= 0:
			key = "%s|%d" % [_name_key(who), index]
		else:
			continue
		var prior = _shape_paints.get(key, {})
		if typeof(prior) == TYPE_DICTIONARY and float(prior.get("at", 0.0)) > now:
			continue
		_store_paint_image(_shape_paints, hash, body, now)
		_shape_paints[key] = {"h": hash, "at": now}


func _pull_shape_paints() -> void:
	var stored := _read_shape_paints()
	for key in stored.keys():
		var row = stored[key]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var prior = _shape_paints.get(key, {})
		if typeof(prior) == TYPE_DICTIONARY and float(prior.get("at", 0.0)) > float(row.get("at", 0.0)):
			continue
		_shape_paints[str(key)] = row


func _read_shape_paints() -> Dictionary:
	var text := ""
	if OS.has_feature("web"):
		text = web_read(WEB_SHAPE_PAINTS)
	elif FileAccess.file_exists(SHAPE_PAINT_PATH):
		var file := FileAccess.open(SHAPE_PAINT_PATH, FileAccess.READ)
		if file != null:
			text = file.get_as_text()
			file.close()
	if text == "":
		return {}
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


func _write_shape_paints(stored: Dictionary) -> void:
	var payload := JSON.stringify(stored)
	if OS.has_feature("web"):
		web_write(WEB_SHAPE_PAINTS, payload)
		return
	var file := FileAccess.open(SHAPE_PAINT_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(payload)
	file.close()


func _store_paint_image(stored: Dictionary, hash: String, body: String, now: float) -> void:
	if hash == "" or body == "":
		return
	var key := "img|" + hash
	var prior = stored.get(key, {})
	if typeof(prior) == TYPE_DICTIONARY and str(prior.get("b", "")) != "":
		if float(prior.get("at", 0.0)) > now:
			return
	stored[key] = {"h": hash, "b": body, "at": now}


func _paint_hashes_used(stored: Dictionary) -> Dictionary:
	var used := {}
	for key in stored.keys():
		if str(key).begins_with("img|"):
			continue
		var row = stored[key]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var hash := str(row.get("h", ""))
		if hash != "":
			used[hash] = true
	return used


func _trim_shape_paints(stored: Dictionary, cap: int) -> void:
	var used := _paint_hashes_used(stored)
	var orphans: Array = []
	for key in stored.keys():
		var text := str(key)
		if text.begins_with("img|") and not used.has(text.substr(4)):
			orphans.append(text)
	for key in orphans:
		stored.erase(key)
	while stored.size() > cap:
		used = _paint_hashes_used(stored)
		var oldest := ""
		var oldest_at := 0.0
		var found := false
		var oldest_any := ""
		var oldest_any_at := 0.0
		var found_any := false
		for key in stored.keys():
			var text := str(key)
			var row = stored[key]
			var at := 0.0
			if typeof(row) == TYPE_DICTIONARY:
				at = float(row.get("at", 0.0))
			if not found_any or at < oldest_any_at:
				oldest_any = text
				oldest_any_at = at
				found_any = true
			var held := text.begins_with("img|") and used.has(text.substr(4))
			if held:
				continue
			if not found or at < oldest_at:
				oldest = text
				oldest_at = at
				found = true
		var drop := oldest if found else oldest_any
		if drop == "":
			return
		stored.erase(drop)


func _post_bus(payload: String) -> void:
	var literal := "'" + payload.replace("\\", "\\\\").replace("'", "\\'").replace("\r", "").replace("\n", "\\n") + "'"
	JavaScriptBridge.eval("try{if(window.__shiftrig_bus)window.__shiftrig_bus.postMessage(" + literal + ");}catch(e){}", true)
	if payload.begins_with("{"):
		payload = "{\"from\":\"%s\",%s" % [_relay_identity(), payload.substr(1)]
	_relay_send(payload)


func _install_bus() -> void:
	if not OS.has_feature("web") or _bus_ready:
		return
	_bus_ready = true
	JavaScriptBridge.eval("""
		(function () {
			if (window.__shiftrig_bus_ready) return;
			window.__shiftrig_bus_ready = 1;
			window.__shiftrig_inbox = [];
			var push = function (text) {
				window.__shiftrig_inbox.push(String(text));
				if (window.__shiftrig_inbox.length > 80) window.__shiftrig_inbox.shift();
			};
			try {
				var ch = new BroadcastChannel('shiftrig');
				window.__shiftrig_bus = ch;
				ch.onmessage = function (ev) { push(ev.data); };
			} catch (e) {}
			window.addEventListener('storage', function (ev) {
				if (!ev || !ev.key) return;
				if (ev.key.indexOf('shiftrig_') === 0) push('{"t":"storage","key":"' + ev.key + '"}');
			});
		})();
	""", true)


func _reload_party() -> void:
	var disk := _read_party()
	var rev := int(disk.get("rev", 0))
	var pruned := _prune_party(disk)
	var leader := str(pruned.get("leader", ""))
	var members: Array = pruned.get("members", [])
	var beats: Dictionary = pruned.get("beats", {})
	var changed := bool(pruned.get("changed", false))
	if has_profile() and (_name_key(leader) == _name_key(profile_name) or _list_has_name(members, profile_name)):
		_party_leader = leader
		_party_members = members.duplicate()
	else:
		_clear_party_local()
	_party_stamp = _party_text()
	if changed:
		if _store_party_disk(leader, members, beats, false, rev) and _party_roster_changed(disk, leader, members):
			announce("party")


func _save_party() -> void:
	var names := _party_name_list(_party_members)
	var leader := _clean_name(_party_leader)
	if leader == "" or not _list_has_name(names, leader):
		leader = ""
		names = []
	var beats := _party_beats(_read_party(), names, true)
	_party_leader = leader
	_party_members = names
	_party_stamp = _party_text()
	_store_party_disk(leader, names, beats, true)


# A lobby with no heartbeat is left over from a closed game. A stale leader
# ends it. A stale member drops out and the others stay.
func _prune_party(disk: Dictionary) -> Dictionary:
	var now := float(Time.get_unix_time_from_system())
	var members := _party_name_list(disk.get("members", []))
	var leader := _clean_name(str(disk.get("leader", "")))
	var raw_beats = disk.get("beats", {})
	var beats: Dictionary = {}
	if raw_beats is Dictionary:
		beats = raw_beats.duplicate()
	if members.is_empty() and leader == "":
		return {"leader": "", "members": [], "beats": {}, "changed": false}
	if beats.is_empty():
		return {"leader": "", "members": [], "beats": {}, "changed": true}
	var living: Array = []
	var living_beats := {}
	var changed := false
	for who in members:
		var key := _name_key(str(who))
		var beat := float(beats.get(key, 0.0))
		if beat <= 0.0:
			beat = now
			changed = true
		elif now - beat > PARTY_STALE:
			changed = true
			continue
		living.append(str(who))
		living_beats[key] = beat
	if leader == "" or not _list_has_name(living, leader):
		return {"leader": "", "members": [], "beats": {}, "changed": true}
	if living.size() != members.size():
		changed = true
	return {"leader": leader, "members": living, "beats": living_beats, "changed": changed}


func _touch_party_beat() -> void:
	if not in_party():
		return
	var disk := _read_party()
	var rev := int(disk.get("rev", 0))
	var pruned := _prune_party(disk)
	var leader := str(pruned.get("leader", ""))
	var members: Array = pruned.get("members", [])
	var beats: Dictionary = pruned.get("beats", {})
	if not _list_has_name(members, profile_name) and _name_key(leader) != _name_key(profile_name):
		_clear_party_local()
		if bool(pruned.get("changed", false)):
			if _store_party_disk(leader, members, beats, false, rev):
				announce("party")
		return
	beats[_name_key(profile_name)] = float(Time.get_unix_time_from_system())
	_party_leader = leader
	_party_members = members.duplicate()
	_party_stamp = _party_text()
	var changed := bool(pruned.get("changed", false))
	if _store_party_disk(leader, members, beats, false, rev) and changed:
		announce("party")


func _clear_party_local() -> void:
	_party_leader = ""
	_party_members = []
	_party_stamp = _party_text()


func _party_name_list(raw) -> Array:
	var names: Array = []
	if raw is Array:
		for item in raw:
			var who := _clean_name(str(item))
			if who != "" and not _list_has_name(names, who):
				names.append(who)
	return names


func _party_beats(disk: Dictionary, members: Array, stamp_self: bool) -> Dictionary:
	var beats := {}
	var raw = disk.get("beats", {})
	var prior: Dictionary = {}
	if raw is Dictionary:
		prior = raw
	var now := float(Time.get_unix_time_from_system())
	for who in members:
		var key := _name_key(str(who))
		var beat := float(prior.get(key, 0.0))
		if beat <= 0.0 or (stamp_self and key == _name_key(profile_name)):
			beat = now
		beats[key] = beat
	return beats


func _party_roster_changed(disk: Dictionary, leader: String, members: Array) -> bool:
	if _name_key(leader) != _name_key(str(disk.get("leader", ""))):
		return true
	var prior := _party_name_list(disk.get("members", []))
	if prior.size() != members.size():
		return true
	for who in members:
		if not _list_has_name(prior, str(who)):
			return true
	return false


func _store_party_disk(leader: String, members: Array, beats: Dictionary, revive: bool = false, expected_rev: int = -1) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	var current := _read_party()
	if expected_rev >= 0 and int(current.get("rev", 0)) != expected_rev:
		return false
	var cur_leader := _clean_name(str(current.get("leader", "")))
	var cur_members := _party_name_list(current.get("members", []))
	var cur_empty := cur_leader == "" and cur_members.is_empty()
	if not revive and leader != "":
		if cur_empty:
			return false
		if not _list_has_name(cur_members, profile_name) and _name_key(cur_leader) != _name_key(profile_name):
			return false
	var seq := int(current.get("seq", 0))
	# A clear, or the first write into an empty slot, starts a new generation.
	if revive and (leader == "" or cur_empty):
		seq += 1
	var rev := int(current.get("rev", 0)) + 1
	var payload := JSON.stringify({
		"leader": leader,
		"members": members,
		"beats": beats,
		"rev": rev,
		"seq": seq,
	})
	web_write(WEB_PARTY, payload)
	var file := FileAccess.open(PARTY_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(payload)
		file.close()
	flush_storage()
	return true


func _read_party() -> Dictionary:
	if OS.has_feature("web"):
		var text := web_read(WEB_PARTY)
		if text != "":
			var parsed = JSON.parse_string(text)
			if typeof(parsed) == TYPE_DICTIONARY:
				return parsed
	if not FileAccess.file_exists(PARTY_PATH):
		return {}
	var file := FileAccess.open(PARTY_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed
	return {}


func _party_text() -> String:
	var parts := PackedStringArray()
	parts.append(_name_key(_party_leader))
	for raw in _party_members:
		parts.append(_name_key(str(raw)))
	return "|".join(parts)


func _union_name_list(primary: Array, extra: Array) -> Array:
	var out: Array = []
	for raw in primary:
		var who := _clean_name(str(raw))
		if who != "" and not _list_has_name(out, who):
			out.append(who)
	for raw in extra:
		var who := _clean_name(str(raw))
		if who != "" and not _list_has_name(out, who):
			out.append(who)
	return out


func _without_name(names: Array, person: String) -> Array:
	var out: Array = []
	var key := _name_key(person)
	for raw in names:
		if _name_key(str(raw)) == key:
			continue
		out.append(str(raw))
	return out


func _list_has_name(names: Array, person: String) -> bool:
	var key := _name_key(person)
	for raw in names:
		if _name_key(str(raw)) == key:
			return true
	return false


func _invite_fingerprint() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for from_name in invites_for_me():
		parts.append(from_name)
	return "|".join(parts)


func _invite_pair(from_name: String, to_name: String) -> String:
	return _name_key(from_name) + "\n" + _name_key(to_name)


func _read_account_rows() -> Array:
	var from_file := _read_account_file()
	var from_web := _read_account_web()
	if from_web.is_empty():
		return from_file
	if from_file.is_empty():
		return from_web
	return _union_accounts(from_web, from_file)


func _read_account_file() -> Array:
	if not FileAccess.file_exists(PATH):
		return []
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return []
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var raw = parsed.get("accounts", [])
	if typeof(raw) != TYPE_ARRAY:
		return []
	var prepared: Dictionary = _prepare_accounts(raw)
	var rows = prepared.get("accounts", [])
	if rows is Array:
		return rows
	return []


func _read_account_web() -> Array:
	var text := web_read(WEB_ACCOUNTS)
	if text == "":
		return []
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return []
	var raw = parsed.get("accounts", [])
	if typeof(raw) != TYPE_ARRAY:
		return []
	var prepared: Dictionary = _prepare_accounts(raw)
	var rows = prepared.get("accounts", [])
	if rows is Array:
		return rows
	return []


func _union_accounts(primary: Array, extra: Array) -> Array:
	var by := {}
	var order: Array[String] = []
	for row in extra:
		_put_account(by, order, row)
	for row in primary:
		_put_account(by, order, row)
	var out: Array = []
	for key in order:
		out.append(by[key])
	return out


func _put_account(by: Dictionary, order: Array[String], row) -> void:
	if typeof(row) != TYPE_DICTIONARY:
		return
	var key := _name_key(str(row.get("username", "")))
	if key == "":
		return
	if not by.has(key):
		order.append(key)
	by[key] = row


func _read_invite_rows() -> Array:
	if OS.has_feature("web"):
		var text := web_read(WEB_INVITES)
		if text != "":
			var parsed = JSON.parse_string(text)
			if typeof(parsed) == TYPE_ARRAY:
				return parsed
	return _read_invite_file()


func _read_invite_file() -> Array:
	if not FileAccess.file_exists(INVITE_PATH):
		return []
	var file := FileAccess.open(INVITE_PATH, FileAccess.READ)
	if file == null:
		return []
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_ARRAY:
		return []
	return parsed


func _union_invites(primary: Array, extra: Array) -> Array:
	var by := {}
	var order: Array[String] = []
	for row in primary:
		_put_invite(by, order, row)
	for row in extra:
		_put_invite(by, order, row)
	var out: Array = []
	for key in order:
		out.append(by[key])
	return out


func _put_invite(by: Dictionary, order: Array[String], row) -> void:
	if typeof(row) != TYPE_DICTIONARY:
		return
	var from_name := _clean_name(str(row.get("from", "")))
	var to_name := _clean_name(str(row.get("to", "")))
	if from_name == "" or to_name == "":
		return
	var pair := _name_key(from_name) + "\n" + _name_key(to_name)
	if not by.has(pair):
		order.append(pair)
	by[pair] = {"to": to_name, "from": from_name}


func _adopt(row: Dictionary) -> void:
	guest = false
	profile_name = str(row.get("username", ""))
	division = int(row.get("division", 0))
	tier = int(row.get("tier", 3))
	wp = int(row.get("wp", 0))
	last_user = profile_name
	_name_send = 0.0
	_save()
	_reload_party()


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
	var key := _name_key(username)
	if key == "":
		return -1
	for index in _accounts.size():
		var row = _accounts[index]
		if typeof(row) == TYPE_DICTIONARY and _name_key(str(row.get("username", ""))) == key:
			return index
	return -1


func _name_key(raw: String) -> String:
	return _clean_name(raw).to_lower()


func _clean_name(raw: String) -> String:
	var parts := raw.strip_edges().split(" ", false)
	return " ".join(parts)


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


func _remember_account(account: Dictionary) -> void:
	var cleaned := _clean_name(str(account.get("username", "")))
	if cleaned == "" or str(account.get("password", "")) == "":
		return
	var row := {
		"username": cleaned,
		"password": str(account.get("password", "")),
		"question": int(account.get("question", 0)),
		"question_text": str(account.get("question_text", "")),
		"answer": str(account.get("answer", "")),
		"division": int(account.get("division", 0)),
		"tier": int(account.get("tier", 3)),
		"wp": int(account.get("wp", 0)),
		"rank_at": float(account.get("rank_at", 0.0)),
	}
	var index := _find(cleaned)
	if index >= 0:
		_accounts[index] = row
	else:
		_accounts.append(row)


func _account_wire(row: Dictionary) -> Dictionary:
	return {
		"name": str(row.get("username", "")),
		"password": str(row.get("password", "")),
		"question": int(row.get("question", 0)),
		"question_text": str(row.get("question_text", "")),
		"answer": str(row.get("answer", "")),
		"division": int(row.get("division", 0)),
		"tier": int(row.get("tier", 3)),
		"wp": int(row.get("wp", 0)),
		"rank_at": float(row.get("rank_at", 0.0)),
	}


func _reset_fields(username: String, question: int, answer: String, new_password: String, custom_question: String) -> Dictionary:
	return {
		"name": _clean_name(username),
		"question": question,
		"question_text": custom_question.strip_edges(),
		"answer": _hash(answer.strip_edges().to_lower()),
		"password": _hash(new_password),
	}


func _push_saved_accounts() -> void:
	if _accounts.is_empty() or not relay_is_open():
		return
	var rows: Array = []
	for row in _accounts:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		rows.append(_account_wire(row))
	if rows.is_empty():
		return
	_relay_send(JSON.stringify({"t": "account", "op": "ensure", "id": "sync", "rows": rows}))
	for row in _accounts:
		if typeof(row) == TYPE_DICTIONARY:
			_push_rank(row)


func _push_rank(row: Dictionary) -> void:
	if not OS.has_feature("web") or not relay_is_open() or typeof(row) != TYPE_DICTIONARY:
		return
	var wire := _account_wire(row)
	wire["t"] = "account"
	wire["op"] = "rank"
	wire["id"] = "rank"
	_relay_send(JSON.stringify(wire))


func _account_call(op: String, fields: Dictionary, seconds: float) -> Dictionary:
	var id := "%d-%d" % [Time.get_ticks_msec(), randi()]
	var payload := {"t": "account", "op": op, "id": id}
	for key in fields.keys():
		payload[str(key)] = fields[key]
	_relay_send(JSON.stringify(payload))
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if _account_box.has(id):
			var found = _account_box[id]
			_account_box.erase(id)
			if typeof(found) == TYPE_DICTIONARY:
				return found
			return {}
		await get_tree().process_frame
	return {}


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
	var prepared: Dictionary = _prepare_accounts(raw)
	_accounts = prepared.get("accounts", [])
	if bool(prepared.get("changed", false)):
		_save()


func _prepare_accounts(raw: Array) -> Dictionary:
	var kept: Array = []
	var seen := {}
	var changed := false
	var stamped := float(Time.get_unix_time_from_system())
	for row in raw:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var total := _total_of(int(row.get("division", 0)), int(row.get("tier", 3)), int(row.get("wp", 0)))
		var split := _split_total(maxi(total, 0))
		row["division"] = split.division
		row["tier"] = split.tier
		row["wp"] = split.wp
		var cleaned := _clean_name(str(row.get("username", "")))
		var key := cleaned.to_lower()
		if key == "" or seen.has(key):
			changed = true
			continue
		seen[key] = true
		if str(row.get("username", "")) != cleaned:
			row["username"] = cleaned
			changed = true
		if float(row.get("rank_at", 0.0)) <= 0.0:
			row["rank_at"] = stamped
			changed = true
		kept.append(row)
	return {"accounts": kept, "changed": changed}


func _save() -> void:
	_accounts = _union_accounts(_accounts, _read_account_rows())
	var payload := JSON.stringify({
		"last_user": last_user,
		"accounts": _accounts,
	}, "\t")
	web_write(WEB_ACCOUNTS, payload)
	if _fold_local_board():
		_store_board()
	_board_send = 0.0
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(payload)
	file.close()
	flush_storage()
