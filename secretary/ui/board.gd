extends MarginContainer

signal request(channel: String, payload: Dictionary, reply_id: String)

const GROUPS := [
	"Waiting for you", "Being worked on", "Nobody on it",
	"Looks finished, still open", "Incomplete", "Done"
]
const WORK_ROW := preload("WorkRow.tscn")
const OPEN_ITEM := "capability:mcp.proxy:minerva_docket_gui_open"

@onready var _work: VBoxContainer = %Work
@onready var _scroll: ScrollContainer = %Scroll
@onready var _details: RichTextLabel = %Details
@onready var _feedback: Label = %Feedback
@onready var _done: Button = %Done
@onready var _open_item: Button = %OpenItem
@onready var _show_done: CheckButton = %ShowDone
@onready var _poll: Timer = %Poll

var _rows: Array = []
var _selected: Dictionary = {}
var _selected_button: Button = null
var _has_read := false
var _checked_at := ""
var _busy := false
var _unavailable := true
var _read_only := ""
var _reply_seq := 0


func _ready() -> void:
	%Refresh.pressed.connect(_refresh)
	_show_done.toggled.connect(func(_shown: bool) -> void: _draw())
	_done.pressed.connect(_change_done)
	_open_item.pressed.connect(_open_link)
	_poll.timeout.connect(_refresh)


func _on_panel_loaded(_context: Dictionary) -> void:
	_poll.start()
	_refresh()


func _on_panel_unload() -> void:
	_poll.stop()


func _refresh() -> void:
	if _busy:
		return
	_busy = true
	_update_actions()
	var reply := await _send("secretary_board", {})
	if not is_inside_tree():
		return
	_busy = false
	if not reply.get("ok", false) or not reply.get("rows") is Array:
		_unavailable = true
		var stale := "\nShowing the last successful read from %s." % _checked_at if _has_read else ""
		_feedback.text = "%s%s" % [reply.get("error", "Desk unavailable."), stale]
		_feedback.show()
		_update_actions()
		return
	_unavailable = false
	_has_read = true
	_checked_at = str(reply.get("checked_at", "an unknown time"))
	_read_only = str(reply.get("read_only", ""))
	var rows: Array = reply["rows"]
	if rows != _rows:
		_rows = rows
		_draw()
	else:
		_update_actions()
	if not _read_only.is_empty():
		_feedback.text = "Desk is read-only. " + _read_only
	elif _rows.is_empty():
		_feedback.text = "There are no work records on this desk."
	else:
		_feedback.text = ""
	_feedback.visible = not _feedback.text.is_empty()


func _send(channel: String, args: Dictionary) -> Dictionary:
	var ipc: Node = get_node_or_null("_MinervaIPC")
	if ipc == null:
		return {"error": "The board cannot reach its backend."}
	var reply: Dictionary
	if ipc.has_method("request_bulk"):
		reply = await ipc.request_bulk(channel, args, 25000)
	else:
		_reply_seq += 1
		var reply_id := "secretary-%d-%d" % [get_instance_id(), _reply_seq]
		request.emit(channel, args, reply_id)
		reply = await ipc.await_reply(reply_id, 25000)
	var body: Variant = reply.get("result")
	if bool(reply.get("success", false)) and body is Dictionary:
		return body
	return {"error": str(reply.get("error_message", "The desk did not answer."))}


func _draw() -> void:
	var selected_id := str(_selected.get("id", ""))
	var scroll_top := _scroll.scroll_vertical
	_selected = {}
	_selected_button = null
	for child: Node in _work.get_children():
		_work.remove_child(child)
		child.queue_free()
	for group: String in GROUPS:
		if group == "Done" and not _show_done.button_pressed:
			continue
		var heading := Label.new()
		heading.text = group
		heading.add_theme_font_size_override("font_size", 18)
		_work.add_child(heading)
		var count := 0
		for record: Dictionary in _rows:
			if record.get("group") != group:
				continue
			count += 1
			var title := _add_row(record)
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
	var evidence: Label = card.get_node("%Evidence")
	var release: Label = card.get_node("%Release")
	title.text = str(record.get("title", "Untitled"))
	title.tooltip_text = title.text
	title.pressed.connect(_select.bind(record, title))
	var who: Array = record.get("who") if record.get("who") is Array else []
	var facts := PackedStringArray()
	if not who.is_empty():
		facts.append(", ".join(who))
	facts.append("As of %s%s" % [_known(record, "as_of"), _age(record)])
	facts.append("Recorded by " + _known(record, "written_by"))
	evidence.text = " · ".join(facts)
	release.text = "Main %s  ·  Installed %s  ·  Released %s" % [
		_mark(record.get("on_main")), _mark(record.get("installed")), _mark(record.get("released"))
	]
	return title


func _age(record: Dictionary) -> String:
	var stamp: Variant = record.get("as_of_unix")
	if not stamp is float and not stamp is int:
		return ""
	var elapsed := int(Time.get_unix_time_from_system() - float(stamp))
	if elapsed < 0:
		return " (in the future)"
	if elapsed < 60:
		return " (less than a minute ago)"
	if elapsed < 3600:
		return " (%dm ago)" % floori(elapsed / 60.0)
	if elapsed < 86400:
		return " (%dh ago)" % floori(elapsed / 3600.0)
	return " (%dd ago)" % floori(elapsed / 86400.0)


func _mark(value: Variant) -> String:
	if value is bool:
		return "Yes" if value else "No"
	return "Unknown"


func _known(record: Dictionary, key: String) -> String:
	var value := str(record.get(key, "")).strip_edges()
	return "Unknown" if value.is_empty() else value


func _select(record: Dictionary, title: Button) -> void:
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
		for key: String in ["waiting_for", "problem", "tracker_item"]:
			var value := str(_selected.get(key, ""))
			if not value.is_empty():
				lines.append(value)
		_details.text = "\n".join(lines)
	_update_actions()


func _update_actions() -> void:
	_done.text = "Not done after all" if _selected.get("done", false) else "Done"
	_done.disabled = _busy or _unavailable or _selected.is_empty() or not _read_only.is_empty()
	_open_item.disabled = _busy or _link_args().is_empty()


func _change_done() -> void:
	if _done.disabled:
		return
	_busy = true
	_update_actions()
	var reply := await _send("secretary_done", {
		"id": _selected["id"], "stamp": _selected["stamp"], "done": not _selected["done"]
	})
	if not is_inside_tree():
		return
	_busy = false
	if not reply.get("ok", false):
		_feedback.text = str(reply.get("error", "Could not confirm the change. Refresh before trying again."))
		_feedback.show()
		_unavailable = true
		_update_actions()
		return
	_refresh()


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
	var reply := await _send(OPEN_ITEM, args)
	if is_inside_tree() and reply.has("error"):
		_feedback.text = str(reply["error"])
		_feedback.show()
