extends MarginContainer

signal request(channel: String, payload: Dictionary, reply_id: String)

const GROUPS := [
	"Waiting for you", "Being worked on", "Nobody on it",
	"Looks finished, still open", "Agents with no known work", "Incomplete", "Done"
]
const WORK_ROW := preload("WorkRow.tscn")
const REQUEST_ROW := preload("RequestRow.tscn")
const OPEN_ITEM := "capability:mcp.proxy:minerva_docket_gui_open"
const MAX_SESSION_AGE_SECONDS := 45.0

@onready var _work: VBoxContainer = %Work
@onready var _scroll: ScrollContainer = %Scroll
@onready var _details: RichTextLabel = %Details
@onready var _feedback: Label = %Feedback
@onready var _action_feedback: RichTextLabel = %ActionFeedback
@onready var _refresh_button: Button = %Refresh
@onready var _done: Button = %Done
@onready var _open_item: Button = %OpenItem
@onready var _show_done: CheckButton = %ShowDone
@onready var _poll: Timer = %Poll
@onready var _session_status: Label = %SessionStatus
@onready var _session_links: OptionButton = %SessionLinks
@onready var _session_person: OptionButton = %SessionPerson
@onready var _session_expiry: Timer = %SessionExpiry
@onready var _desk_setup: Button = %DeskSetup

var _rows: Array = []
var _selected: Dictionary = {}
var _selected_button: Button = null
var _has_read := false
var _checked_at: Dictionary = {}
var _busy := false
var _unavailable := true
var _read_only := ""
var _reply_seq := 0
var _panel_generation := 0
var _action_generation := 0
var _reply_feedback_id := ""
var _reply_feedback_row: Dictionary = {}
var _session_board: Dictionary = {}
var _sessions_stale := true
var _session_menu_row := ""
var _menu_delayed_refresh := false
var _pending_board_push := false
var _session_labels: Array[Label] = []
var _desk_path := ""
var _create_desk := false
var _reply_drafts: Dictionary = {}
var _reply_buttons: Array[Button] = []


func _ready() -> void:
	_refresh_button.pressed.connect(func() -> void:
		if _busy:
			return
		if _reply_feedback_id.is_empty():
			_clear_action_feedback()
		_refresh(true))
	_show_done.toggled.connect(func(_shown: bool) -> void:
		if _reply_feedback_id.is_empty():
			_clear_action_feedback()
		_draw())
	_done.pressed.connect(_change_done)
	_open_item.pressed.connect(_open_link)
	_desk_setup.pressed.connect(_setup_desk)
	_session_links.item_selected.connect(_change_session_link)
	_session_person.get_popup().popup_hide.connect(_session_menu_closed)
	_session_links.get_popup().popup_hide.connect(_session_menu_closed)
	_session_expiry.timeout.connect(_expire_sessions)
	_poll.timeout.connect(_refresh)


func _on_panel_loaded(_context: Dictionary) -> void:
	_panel_generation += 1
	_busy = false
	_unavailable = true
	_sessions_stale = true
	_poll.start()
	_refresh(true)


func _on_panel_unload() -> void:
	_panel_generation += 1
	_busy = false
	_unavailable = true
	_poll.stop()
	_session_expiry.stop()
	_menu_delayed_refresh = false
	_pending_board_push = false


func receive(channel: String, _payload: Dictionary) -> void:
	if channel == "secretary.board_changed":
		if _busy:
			_pending_board_push = true
		else:
			_refresh()


func _same_panel(generation: int) -> bool:
	return is_inside_tree() and generation == _panel_generation


func _refresh(fresh: bool = false) -> void:
	if _busy:
		return
	if _session_menu_open():
		_menu_delayed_refresh = true
		return
	_busy = true
	_update_actions()
	var generation := _panel_generation
	var began_at := Time.get_ticks_msec()
	var reply := await _send("secretary_board", {"fresh": fresh})
	if not _same_panel(generation):
		return
	_busy = false
	if _pending_board_push:
		_pending_board_push = false
		_refresh.call_deferred()
	if not reply.get("ok", false) or not reply.get("rows") is Array:
		var was_available := not _unavailable
		_unavailable = true
		_sessions_stale = true
		_session_expiry.stop()
		var stale := "\nLast successful read %s." % _age(_checked_at) if _has_read else ""
		_feedback.text = "%s%s" % [reply.get("error", "Desk unavailable."), stale]
		_feedback.tooltip_text = str(_checked_at.get("exact", ""))
		_feedback.show()
		_session_status.hide()
		_desk_path = str(reply.get("desk_path", ""))
		_create_desk = reply.get("create_desk", false)
		_desk_setup.text = "Create desk" if _create_desk else "Open desk"
		_desk_setup.visible = not _desk_path.is_empty()
		if was_available:
			_draw()
		else:
			_update_ages()
			_update_actions()
		return
	var redraw := _unavailable or _sessions_stale
	_unavailable = false
	_desk_path = ""
	_desk_setup.hide()
	_checked_at = reply.get("checked_at", {})
	var now := Time.get_unix_time_from_system()
	var reading_age := now - float(_checked_at.get("unix", now))
	var request_age := (Time.get_ticks_msec() - began_at) / 1000.0
	var time_left := MAX_SESSION_AGE_SECONDS - maxf(reading_age, request_age)
	_sessions_stale = time_left <= 0.0
	if _sessions_stale:
		_session_expiry.stop()
	else:
		_session_expiry.start(time_left)
	_has_read = true
	_read_only = str(reply.get("read_only", ""))
	var rows: Array = reply["rows"]
	_check_reply_feedback(rows)
	var sessions: Dictionary = reply.get("session_board", {})
	if redraw or _sessions_stale or rows != _rows or sessions != _session_board:
		_rows = rows
		_session_board = sessions
		_draw()
	else:
		_update_ages()
		_update_actions()
	if not _read_only.is_empty():
		_feedback.text = "Desk is read-only. " + _read_only
	elif _rows.is_empty():
		_feedback.text = "There are no work records on this desk."
	else:
		_feedback.text = ""
	_feedback.visible = not _feedback.text.is_empty()
	_feedback.tooltip_text = ""
	var sources: Array = sessions.get("unavailable", [])
	var message := "State unknown · %s" % ", ".join(sources) if not sources.is_empty() else ""
	var choice_error := str(sessions.get("choice_error", ""))
	_session_status.text = (message + "\n" + choice_error).strip_edges()
	if _sessions_stale:
		_session_status.text = "Session evidence expired. Current state is unknown."
	_session_status.visible = not _session_status.text.is_empty()


func _send(channel: String, args: Dictionary) -> Dictionary:
	var ipc: Node = get_node_or_null("_MinervaIPC")
	if ipc == null:
		return {"error": "The board cannot reach its backend."}
	var received: Variant
	if ipc.has_method("request_bulk"):
		received = await ipc.call("request_bulk", channel, args, 25000)
	else:
		_reply_seq += 1
		var reply_id := "secretary-%d-%d" % [get_instance_id(), _reply_seq]
		request.emit(channel, args, reply_id)
		received = await ipc.call("await_reply", reply_id, 25000)
	if not received is Dictionary:
		return {"error": "The desk did not answer."}
	var reply: Dictionary = received
	var body: Variant = reply.get("result")
	if reply.get("success", false) == true and body is Dictionary:
		return body
	return {"error": str(reply.get("error_message", "The desk did not answer."))}


func _draw() -> void:
	var selected_id := str(_selected.get("id", ""))
	var scroll_top := _scroll.scroll_vertical
	var focus: Control = get_viewport().gui_get_focus_owner()
	var edit: TextEdit = focus as TextEdit
	var draft_key := str(edit.get_meta("draft_key", "")) if edit != null else ""
	var caret := Vector2i(edit.get_caret_line(), edit.get_caret_column()) if not draft_key.is_empty() else Vector2i.ZERO
	_selected = {}
	_selected_button = null
	_session_labels.clear()
	_reply_buttons.clear()
	for child: Node in _work.get_children():
		_work.remove_child(child)
		child.queue_free()
	for group: String in GROUPS:
		if group == "Done" and not _show_done.button_pressed:
			continue
		if group == "Agents with no known work":
			_draw_unassigned(group)
			continue
		var heading := Label.new()
		heading.text = group
		heading.add_theme_font_size_override("font_size", 18)
		_work.add_child(heading)
		var count := 0
		for record: Dictionary in _rows:
			var group_key := "recorded_group" if _sessions_stale else "group"
			if record.get(group_key) != group:
				continue
			count += 1
			var title := _add_row(record)
			for request_row: Dictionary in record.get("requests", []):
				_add_request(title.get_parent(), request_row, draft_key, caret)
			if record.get("id") == selected_id:
				title.set_pressed_no_signal(true)
				_selected = record
				_selected_button = title
		if count == 0:
			heading.hide()
	_scroll.set_deferred("scroll_vertical", scroll_top)
	_show_details()


func _add_row(record: Dictionary) -> Button:
	var card := WORK_ROW.instantiate() as PanelContainer
	_work.add_child(card)
	var title: Button = card.get_node("%Title")
	var summary: Label = card.get_node("%Summary")
	var evidence: Label = card.get_node("%Evidence")
	var release: Label = card.get_node("%Release")
	card.set_meta("work_record", record)
	title.text = str(record.get("title", "Untitled"))
	title.tooltip_text = title.text
	title.pressed.connect(_select.bind(record, title))
	var waiting := str(record.get("waiting_for", "")).strip_edges()
	summary.text = "Next step  " + _known(record, "next_step") if waiting.is_empty() else "Waiting for  " + waiting
	evidence.text = _evidence(record)
	summary.visible = not record.get("request_only", false)
	evidence.visible = summary.visible
	var exact := PackedStringArray()
	for key: String in ["waiting", "confirmed"]:
		var moment: Dictionary = record.get(key, {})
		if not moment.is_empty():
			exact.append("%s %s" % [key.capitalize(), moment["exact"]])
	evidence.tooltip_text = "\n".join(exact)
	release.visible = record.get("on_main") is bool or record.get("installed") is bool or record.get("released") is bool
	release.text = "Main %s  ·  Installed %s  ·  Released %s" % [
		_mark(record.get("on_main")), _mark(record.get("installed")), _mark(record.get("released"))
	]
	if not _sessions_stale:
		for session: Dictionary in record.get("session_views", []):
			_add_session_label(release.get_parent(), session)
		var missing: Array = record.get("unconfirmed", [])
		if not missing.is_empty():
			_add_label(release.get_parent(), "No confirmed running session · " + ", ".join(missing))
	return title


func _add_request(parent: Node, request_row: Dictionary, focus_key: String, caret: Vector2i) -> void:
	var card := REQUEST_ROW.instantiate() as VBoxContainer
	parent.add_child(card)
	var question: Label = card.get_node("Question")
	var status: Label = card.get_node("Status")
	var asked_by: Label = card.get_node("Asked")
	var saved: Label = card.get_node("SavedReply")
	var earlier: Label = card.get_node("EarlierReply")
	var editor: TextEdit = card.get_node("Reply")
	var send: Button = card.get_node("Actions/Send")
	var retry: Button = card.get_node("Actions/Retry")
	var notice: Label = card.get_node("Notice")
	var can_wake: bool = request_row.get("wakeable", false)
	if not can_wake:
		send.text = "Save reply"
	var draft_key := str(request_row.get("draft_key", ""))
	var binding := str(request_row.get("binding", ""))
	var remembered: Dictionary = _reply_drafts.get(draft_key, {})
	var draft := str(remembered.get("text", ""))
	question.text = str(request_row.get("question", ""))
	question.visible = not question.text.is_empty()
	var problem := str(request_row.get("problem", ""))
	if not problem.is_empty():
		status.text = "Incomplete request · " + problem
		editor.text = draft
		editor.visible = not draft.is_empty()
		editor.editable = false
		var actions: HBoxContainer = card.get_node("Actions")
		actions.hide()
		notice.hide()
		return
	var asked: Dictionary = request_row.get("asked", {})
	asked_by.text = "%s · %s" % [request_row.get("asked_by", ""), _age(asked)]
	asked_by.tooltip_text = str(asked.get("exact", ""))
	asked_by.show()
	status.text = "Waiting for your answer"
	var reply: Dictionary = request_row.get("reply", {})
	var prior: Dictionary = request_row.get("earlier_reply", {})
	var session: Dictionary = request_row.get("session", {})
	if not prior.is_empty():
		earlier.text = "Answer to the earlier request\n" + str(prior.get("text", ""))
		earlier.show()
	var state := str(request_row.get("state", ""))
	if not reply.is_empty():
		saved.text = str(reply.get("text", ""))
		saved.show()
		var detail := "Your agent has your answer" if state == "Picked up" else state
		if not can_wake and (state == "Saved" or state == "Saved, not woken"):
			detail = "Saved. Secretary cannot wake this session, so let it know yourself."
		elif request_row.get("retry_failed", false):
			detail = state + ". The last retry did not reach the session."
		elif state == "Wake sent" and session.get("source") == "Claude Code":
			detail = "Wake sent. The session may be holding it for your review."
		status.text = detail
		retry.visible = can_wake and state != "Picked up"
		editor.visible = not draft.is_empty()
		send.visible = editor.visible and draft != saved.text
	editor.text = draft
	editor.set_meta("draft_key", draft_key)
	var request_changed: bool = not draft.is_empty() and remembered.get("binding") != binding
	if request_changed:
		notice.text = "The request changed. Review and edit your draft before sending. Your answer here does not approve anything."
	send.set_meta("request_changed", request_changed)
	editor.text_changed.connect(func() -> void:
		if editor.text.is_empty():
			_reply_drafts.erase(draft_key)
		else:
			_reply_drafts[draft_key] = {"text": editor.text, "binding": binding}
		send.set_meta("request_changed", false)
		notice.text = "Your answer here does not approve anything."
		send.visible = reply.is_empty() or editor.text != saved.text
		_update_actions())
	if not focus_key.is_empty() and focus_key == draft_key and editor.visible:
		editor.grab_focus()
		editor.set_caret_line(caret.x)
		editor.set_caret_column(caret.y)
	send.set_meta("draft", editor)
	send.set_meta("notice", notice)
	send.pressed.connect(_reply_to_request.bind(request_row, editor, false))
	retry.pressed.connect(_reply_to_request.bind(request_row, editor, true))
	_reply_buttons.append(send)
	_reply_buttons.append(retry)


func _reply_to_request(request_row: Dictionary, editor: TextEdit, retry: bool) -> void:
	if _busy or _unavailable or not _read_only.is_empty():
		return
	var saved: Dictionary = request_row.get("reply", {})
	var reply_id := 0
	if retry:
		var value: Variant = saved.get("id")
		if not (value is int or value is float):
			return
		var number: float = value
		if number <= 0 or number != floorf(number):
			return
		reply_id = int(number)
	var draft := str(saved.get("text", "")) if retry else editor.text
	var draft_key := str(request_row["draft_key"])
	_clear_action_feedback()
	_busy = true
	_update_actions()
	var generation := _panel_generation
	var response := await _send("secretary_reply", {
		"id": request_row["id"], "stamp": request_row["stamp"],
		"reply_id": reply_id, "reply_text": draft
	})
	if not _same_panel(generation):
		return
	_busy = false
	# The reply result still belongs to this panel after a selection or redraw.
	var action := _action_generation
	if not response.get("ok", false):
		_report_action_error(str(response.get("error", "Reply not confirmed.")), generation, action)
		_update_actions()
		return
	var current_draft: Dictionary = _reply_drafts.get(draft_key, {})
	if not retry and current_draft.get("text") == draft and current_draft.get("binding") == request_row.get("binding"):
		_reply_drafts.erase(draft_key)
	_reply_feedback_id = str(request_row["id"])
	if response.has("warning"):
		_report_action_error("%s. %s" % [response.get("state", "Saved"), response["warning"]], generation, action)
	else:
		_action_feedback.text = str(response.get("state", "Saved"))
		_action_feedback.show()
	_refresh(true)


func _evidence(record: Dictionary) -> String:
	var who: Array = record.get("who") if record.get("who") is Array else []
	var facts := PackedStringArray()
	if not who.is_empty():
		facts.append(", ".join(who))
	var waiting: Dictionary = record.get("waiting", {})
	if not waiting.is_empty():
		facts.append("Waiting " + _age(waiting, false))
	var confirmed: Dictionary = record.get("confirmed", {})
	facts.append("Confirmed %s by %s" % [_age(confirmed), _known(record, "written_by")])
	return " · ".join(facts)


func _update_ages() -> void:
	for card: Node in _work.get_children():
		var record: Dictionary = card.get_meta("work_record", {})
		if not record.is_empty():
			var evidence: Label = card.get_node("%Evidence")
			evidence.text = _evidence(record)
	for label: Label in _session_labels:
		var session: Dictionary = label.get_meta("session")
		label.text = _session_text(session)


func _age(moment: Dictionary, show_ago := true) -> String:
	var stamp: Variant = moment.get("unix")
	if not (stamp is float or stamp is int):
		return "at an unknown time"
	var seconds: float = stamp
	var elapsed := int(Time.get_unix_time_from_system() - seconds)
	if elapsed < 0:
		return "in the future"
	var duration := "less than a minute"
	var units := [[86400, "day"], [3600, "hour"], [60, "minute"]]
	for unit: Array in units:
		var unit_seconds: int = unit[0]
		if elapsed >= unit_seconds:
			var count := floori(float(elapsed) / unit_seconds)
			duration = "%d %s%s" % [count, unit[1], "" if count == 1 else "s"]
			break
	return duration + " ago" if show_ago else duration


func _mark(value: Variant) -> String:
	if value is bool:
		return "Yes" if value else "No"
	return "Unknown"


func _known(record: Dictionary, key: String) -> String:
	var value := str(record.get(key, "")).strip_edges()
	return "Unknown" if value.is_empty() else value


func _select(record: Dictionary, title: Button) -> void:
	_clear_action_feedback()
	if is_instance_valid(_selected_button):
		_selected_button.set_pressed_no_signal(false)
	_selected = record
	_selected_button = title
	title.set_pressed_no_signal(true)
	_show_details()


func _show_details() -> void:
	_details.visible = not _selected.is_empty()
	if _selected.is_empty():
		_details.text = ""
	else:
		var lines := PackedStringArray([
			"Why  " + _known(_selected, "why"),
			"Next step  " + _known(_selected, "next_step")
		])
		var labels := {"waiting_for": "Waiting for", "problem": "Problem", "tracker_item": "Tracker item"}
		for key: String in labels:
			var value := str(_selected.get(key, ""))
			if not value.is_empty():
				lines.append("%s  %s" % [labels[key], value])
		_details.text = "\n".join(lines)
	_draw_session_links()


func _update_actions() -> void:
	_refresh_button.disabled = _busy
	_done.text = "Not done after all" if _selected.get("done", false) else "Done"
	_done.disabled = _busy or _unavailable or _selected.is_empty() or not _read_only.is_empty()
	_done.disabled = _done.disabled or _selected.get("request_only", false)
	_open_item.disabled = _busy or _link_args().is_empty()
	_desk_setup.disabled = _busy
	_session_links.disabled = _busy or _sessions_stale or _selected.is_empty() \
		or _selected.get("request_only", false) or _selected.get("done", false) or not _read_only.is_empty() or _session_links.item_count < 2
	_session_person.disabled = _session_links.disabled
	for button: Button in _reply_buttons:
		var draft: TextEdit = button.get_meta("draft", null) if button.has_meta("draft") else null
		button.disabled = _busy or _unavailable or not _read_only.is_empty() or button.get_meta("request_changed", false) \
			or (draft != null and draft.text.strip_edges().is_empty())
		if draft != null:
			draft.editable = not _unavailable and _read_only.is_empty()
			var notice: Label = button.get_meta("notice")
			notice.visible = draft.visible and draft.editable


func _change_done() -> void:
	if _done.disabled:
		return
	_clear_action_feedback()
	_busy = true
	var generation := _panel_generation
	var action := _action_generation
	_update_actions()
	var reply := await _send("secretary_done", {
		"id": _selected["id"], "stamp": _selected["stamp"], "done": not _selected["done"]
	})
	if not reply.get("ok", false):
		_report_action_error(str(reply.get("error", "Could not confirm the change. Refresh before trying again.")), generation, action)
	if not _same_panel(generation):
		return
	_busy = false
	_refresh(true)


func _setup_desk() -> void:
	if _busy or _desk_path.is_empty():
		return
	_clear_action_feedback()
	_busy = true
	_update_actions()
	var generation := _panel_generation
	var action := _action_generation
	var reply := await _send("secretary_setup_desk", {"path": _desk_path, "create": _create_desk})
	if not reply.get("ok", false):
		_report_action_error(str(reply.get("error", "Could not open the desk.")), generation, action)
	if _same_panel(generation):
		_busy = false
		_refresh(true)


func _link_args() -> Dictionary:
	var link := str(_selected.get("tracker_item", ""))
	var parts := link.split(":", false)
	if parts.size() != 2 or link != parts[0] + ":" + parts[1]:
		return {}
	return {"project": parts[0], "id": parts[1], "focus": true}


func _open_link() -> void:
	var args := _link_args()
	if args.is_empty() or _busy:
		return
	_clear_action_feedback()
	var generation := _panel_generation
	var action := _action_generation
	var reply := await _send(OPEN_ITEM, args)
	if reply.has("error"):
		_report_action_error(str(reply["error"]), generation, action)


func _clear_action_feedback() -> void:
	_action_generation += 1
	_reply_feedback_id = ""
	_reply_feedback_row = {}
	_action_feedback.hide()
	_action_feedback.text = ""


func _check_reply_feedback(rows: Array) -> void:
	if _reply_feedback_id.is_empty():
		return
	for work: Dictionary in rows:
		for request_row: Dictionary in work.get("requests", []):
			if request_row.get("id") == _reply_feedback_id:
				if request_row.get("state") == "Picked up":
					_clear_action_feedback()
				elif _reply_feedback_row.is_empty():
					_reply_feedback_row = request_row
				elif request_row != _reply_feedback_row:
					_clear_action_feedback()
				return
	_clear_action_feedback()


func _report_action_error(message: String, generation: int, action: int) -> void:
	push_warning("Secretary action failed: " + message)
	if _same_panel(generation) and action == _action_generation:
		_action_feedback.text = message
		_action_feedback.show()


func _draw_unassigned(heading: String) -> void:
	var sessions: Array = _session_board.get("unassigned", []).filter(
		func(session: Dictionary) -> bool: return not session.get("link_only", false))
	if _sessions_stale or sessions.is_empty():
		return
	var group := VBoxContainer.new()
	_work.add_child(group)
	var title := Label.new()
	title.text = heading
	title.add_theme_font_size_override("font_size", 18)
	group.add_child(title)
	for session: Dictionary in sessions:
		_add_session_label(group, session)


func _session_name(session: Dictionary) -> String:
	var session_name := str(session.get("name", "")).strip_edges()
	if session_name.is_empty():
		session_name = str(session.get("id", "")).left(12)
	return "%s · %s" % [str(session.get("source", "")), session_name]


func _session_text(session: Dictionary) -> String:
	var activity_label := "Last input " if session.get("source") == "Minerva terminals" else "Last activity "
	var facts := PackedStringArray([_session_name(session), _known(session, "state")])
	var activity: Dictionary = session.get("activity", {})
	if not activity.is_empty():
		facts.append(activity_label + _age(activity))
	var started: Dictionary = session.get("started", {})
	if not started.is_empty():
		facts.append("Started " + _age(started))
	var who := str(session.get("who", ""))
	if not who.is_empty():
		facts.append(who)
	if session.get("changed", false):
		facts.append("Name or folder changed")
	return " · ".join(facts)


func _add_session_label(parent: Node, session: Dictionary) -> void:
	var tooltip := str(session.get("id", ""))
	var folder := str(session.get("folder", ""))
	if not folder.is_empty():
		tooltip += "\nFolder " + folder
	var activity: Dictionary = session.get("activity", {})
	if not activity.is_empty():
		tooltip += "\nActivity " + str(activity["exact"])
	var label := _add_label(parent, _session_text(session))
	label.set_meta("session", session)
	_session_labels.append(label)
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.tooltip_text = tooltip


func _add_label(parent: Node, message: String) -> Label:
	var label := Label.new()
	label.text = message
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label


func _draw_session_links() -> void:
	if _session_menu_open():
		return
	var row_id := str(_selected.get("id", ""))
	var prior_person := ""
	if row_id == _session_menu_row and _session_person.selected > 0:
		prior_person = str(_session_person.get_item_metadata(_session_person.selected))
	_session_menu_row = row_id
	_session_person.clear()
	_session_person.add_item("Link to work")
	_session_person.select(0)
	var people: Array = _selected.get("who") if _selected.get("who") is Array else []
	for person: String in people:
		_session_person.add_item("Link as " + person)
		_session_person.set_item_metadata(_session_person.item_count - 1, person)
		if prior_person == person:
			_session_person.select(_session_person.item_count - 1)
	_session_person.visible = not _sessions_stale and _session_person.item_count > 1 and not _selected.get("done", false)
	_session_links.clear()
	_session_links.add_item("Session links…")
	for session: Dictionary in _session_board.get("unassigned", []):
		if session.get("source") != "Minerva terminals" or session.has("instance"):
			_add_link_choice("Link", session, false)
	for pick: Dictionary in _selected.get("picks", []):
		_add_link_choice("Remove", pick, true)
	_session_links.select(0)
	_update_actions()


func _session_menu_open() -> bool:
	return _session_links.get_popup().visible or _session_person.get_popup().visible


func _session_menu_closed() -> void:
	_after_session_menu.call_deferred()


func _after_session_menu() -> void:
	if not is_inside_tree() or _session_menu_open():
		return
	_draw_session_links()
	if _menu_delayed_refresh:
		_menu_delayed_refresh = false
		_refresh()


func _add_link_choice(verb: String, session: Dictionary, unlink: bool) -> void:
	var id := str(session["id"])
	var instance := str(session.get("instance", ""))
	var observed_at := " · " + instance if not instance.is_empty() else ""
	_session_links.add_item("%s %s · %s%s" % [verb, _session_name(session), id.left(12), observed_at])
	_session_links.get_popup().set_item_tooltip(_session_links.item_count - 1, id + observed_at)
	_session_links.set_item_metadata(_session_links.item_count - 1, {
		"session": {"source": session["source"], "id": id, "instance": session.get("instance", "")},
		"unlink": unlink
	})


func _change_session_link(index: int) -> void:
	if index == 0 or _session_links.disabled or _sessions_stale:
		return
	var args: Dictionary = _session_links.get_item_metadata(index)
	args["id"] = _selected["id"]
	args["stamp"] = _selected["stamp"]
	if _session_person.selected > 0:
		args["session"]["who"] = _session_person.get_item_metadata(_session_person.selected)
	_session_links.select(0)
	_clear_action_feedback()
	_busy = true
	_update_actions()
	var generation := _panel_generation
	var action := _action_generation
	var reply := await _send("secretary_link_session", args)
	if not reply.get("ok", false):
		_report_action_error(str(reply.get("error", "Could not save the link.")), generation, action)
	if _same_panel(generation):
		_busy = false
		_refresh(true)


func _expire_sessions() -> void:
	_sessions_stale = true
	_session_status.text = "Session evidence expired. Current state is unknown."
	_session_status.show()
	_draw()
