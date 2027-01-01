extends SceneTree
## T2 drives the mounted board against real Docket and a disposable Codex app-server.

const DESK_PORT := 40320
const CODEX_PORT := 40318
const PROVIDER_PORT := 40319
const PROJECT := "secretary-t2-desk"
const ANSWER := "  Use the left layout.\nKeep the second drawing unchanged.  "

var _docket_pid := -1
var _codex_pid := -1
var _panel_host: VBoxContainer
var _receiver: WebSocketPeer
var _pending_provider := TCPServer.new()
var _sequence := 0

func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var problem: String = await _exercise()
	if is_instance_valid(_panel_host):
		_panel_host.queue_free()
		await process_frame
	_close_receiver()
	_pending_provider.stop()
	if _docket_pid > 0:
		OS.kill(_docket_pid)
	if problem.is_empty():
		print("PASS: The exact reply was saved first, and one retry queued exactly one pointer.")
		print("=== Results: 1 passed, 0 failed ===")
		quit(0)
	else:
		print("FAIL: ", problem)
		print("=== Results: 0 passed, 1 failed ===")
		quit(1)


func _exercise() -> String:
	var profile := OS.get_environment("SECRETARY_T1_PROFILE")
	var docket_dir := OS.get_environment("SECRETARY_T1_DOCKET_DIR")
	var docket_bin := OS.get_environment("SECRETARY_T1_DOCKET_BIN")
	var candidate := OS.get_environment("SECRETARY_T1_CANDIDATE")
	var codex := OS.get_environment("SECRETARY_T2_CODEX")
	var desk_path := profile.path_join(PROJECT + ".dct")
	if profile.is_empty() or OS.get_user_data_dir() != profile or FileAccess.file_exists(desk_path):
		return "Use a fresh, explicitly named isolated profile."
	if not FileAccess.file_exists(docket_bin) or not FileAccess.file_exists(codex):
		return "Supply the prebuilt disposable Docket and Codex executables."
	# Keep Codex's real turn active with an unanswered loopback provider connection.
	# The queue stays readable, and this case makes no call to an outside model.
	if _pending_provider.listen(PROVIDER_PORT, "127.0.0.1") != OK or not await _start_receiver(codex):
		return "The disposable Codex receiver could not start."
	var started := await _codex("thread/start", {"cwd": profile})
	var thread: Dictionary = started.get("thread", {})
	var thread_id := str(thread.get("id", ""))
	if thread_id.is_empty() or not await _hold_turn(thread_id):
		return "The receiver did not persist its fixture thread."
	_close_receiver()

	_docket_pid = OS.create_process(docket_bin, ["--headless", "--", "serve", "--port", str(DESK_PORT), "--file", desk_path])
	if _docket_pid <= 0:
		return "The disposable Docket executable could not start."
	var deadline := Time.get_ticks_msec() + 6000
	var projects := {}
	while Time.get_ticks_msec() < deadline and not projects.has("projects"):
		projects = await _docket("docket_project_list")
		await create_timer(0.1).timeout
	if projects.get("projects", []).size() != 1 or projects["projects"][0].get("path") != desk_path:
		return "Docket did not open exactly the fixture desk."
	var other_path := profile.path_join("secretary-t2-other.dct")
	var other := await _docket("docket_project_add", {"path": other_path, "mode": "durable", "create": true})
	if other.get("path") != other_path:
		return "Docket did not open the separate fixture project."
	var other_bytes := FileAccess.get_file_as_bytes(other_path)
	var now := Time.get_datetime_string_from_system(true) + "Z"
	var work := await _docket("docket_create", {
		"project": PROJECT, "type": "work_item", "title": "Drawing layout", "tags": ["secretary:work"],
		"description": JSON.stringify({"why": "Choose a layout.", "who": [], "next_step": "Choose", "as_of": now, "written_by": "Fixture agent"})
	})
	var request := await _docket("docket_create", {
		"project": PROJECT, "type": "work_item", "title": "Choose a layout", "tags": ["secretary:request"],
		"description": JSON.stringify({"work_id": work.get("id", ""), "question": "Which layout?",
			"asked_by": "Fixture agent", "asked_at": now, "session": {"source": "Codex", "id": thread_id}})
	})
	if not work.has("id") or not request.has("id"):
		return "The work and linked request could not be made."
	var request_id := str(request["id"])
	var board: Control = await _mount(docket_dir, candidate, desk_path)
	if board == null:
		return "Minerva could not mount the prebuilt Secretary panel."
	var send := await _button(board, "Send")
	if send == null:
		var feedback: Label = board.get_node("%Feedback")
		return "The unanswered request did not appear on its work row. " + feedback.text
	var editor: TextEdit = send.get_parent().get_parent().get_node("Reply")
	editor.text = ANSWER
	editor.text_changed.emit()
	if send.disabled:
		return "The reply button stayed disabled."
	send.pressed.emit()

	var retry := await _button(board, "Retry")
	var first := await _docket("docket_comment", {"action": "list", "project": PROJECT, "item_id": request_id})
	var saved: Array = first.get("comments", [])
	if retry == null or saved.size() != 2 or saved[0].get("text") != ANSWER or not str(saved[1].get("text")).ends_with("Saved, not woken"):
		return "With the receiver closed, the exact reply and no-wake receipt were not present."
	if not await _start_receiver(codex):
		return "The same disposable receiver could not reopen."
	var resumed := await _codex("thread/resume", {"threadId": thread_id})
	if resumed.get("thread", {}).get("id") != thread_id or not await _hold_turn(thread_id):
		return "The exact fixture thread could not resume."
	retry = await _button(board, "Retry")
	if retry == null:
		return "The saved reply was unavailable for a single retry."
	retry.pressed.emit()

	deadline = Time.get_ticks_msec() + 10000
	var queued: Array = []
	while Time.get_ticks_msec() < deadline and queued.is_empty():
		var state := await _codex("thread/queue/list", {"threadId": thread_id})
		queued = state.get("data", [])
		await create_timer(0.1).timeout
	var replies: Array = []
	while Time.get_ticks_msec() < deadline and replies.size() < 3:
		var final := await _docket("docket_comment", {"action": "list", "project": PROJECT, "item_id": request_id})
		replies = final.get("comments", [])
	if queued.size() != 1 or replies.size() != 3 or replies[0] != saved[0] or not str(replies[2].get("text")).ends_with("Wake sent"):
		return "Retry did not leave exactly one queued wake and the same saved reply."
	var input: Array = queued[0].get("input", [])
	var payload := str(input[0].get("text", "")) if input.size() == 1 else ""
	var pointer: Variant = JSON.parse_string(payload.trim_prefix("Secretary reply available in Docket. Read this request comment: "))
	if not pointer is Dictionary or pointer != {"project": PROJECT, "item_id": request_id, "comment_id": saved[0]["id"]}:
		return "The wake did not carry only the exact saved-reply pointer."
	if FileAccess.get_file_as_bytes(other_path) != other_bytes or FileAccess.file_exists(other_path + ".log"):
		return "The other project received a write."
	return ""


func _mount(docket_dir: String, candidate: String, desk_path: String) -> Control:
	var host: Node = root.get_node("SingletonObject")
	host.call("initialize_mcp")
	var manager: Object = host.get("plugin_manager")
	var deadline := Time.get_ticks_msec() + 20000
	while manager == null and Time.get_ticks_msec() < deadline:
		await create_timer(0.1).timeout
		manager = host.get("plugin_manager")
	if manager == null:
		return null
	var database: Object = manager.call("get_db")
	for plugin: Array in [["docket", docket_dir], ["secretary", candidate]]:
		var definition: Object = database.call("get_by_id", plugin[0])
		if definition == null:
			definition = database.call("install", plugin[1].path_join("manifest.json"), "marketplace")
		if definition == null or definition.get("data_directory") != plugin[1]:
			return null
		var loaded: Dictionary = await manager.call("start_plugin", plugin[0])
		if not loaded.get("ok", false):
			return null
	var settings: Object = host.get("plugin_settings_store")
	settings.call("set_value", "plugin:secretary", "desk_file", desk_path)
	settings.call("set_value", "plugin:secretary", "codex_server", "ws://127.0.0.1:%d" % CODEX_PORT)
	_panel_host = VBoxContainer.new()
	root.add_child(_panel_host)
	var scene_host: Script = load("res://Scripts/Services/Plugins/PluginScenePanelHost.gd")
	return scene_host.call("instantiate_into", _panel_host, "secretary", "board", null)

func _button(board: Control, name: String) -> Button:
	var deadline := Time.get_ticks_msec() + 18000
	while Time.get_ticks_msec() < deadline:
		var buttons := board.find_children(name, "Button", true, false)
		for node: Node in buttons:
			var button := node as Button
			if button.is_visible_in_tree() and (name == "Send" or not button.disabled):
				return button
		await create_timer(0.1).timeout
	return null

func _start_receiver(executable: String) -> bool:
	_codex_pid = OS.create_process(executable, ["-c", 'model_provider="secretary_t2"', "-c", 'model="gpt-5.4"',
		"-c", 'model_providers.secretary_t2={name="Local",base_url="http://127.0.0.1:%d/v1",wire_api="responses"}' % PROVIDER_PORT,
		"app-server", "--listen", "ws://127.0.0.1:%d" % CODEX_PORT])
	if _codex_pid <= 0:
		return false
	var deadline := Time.get_ticks_msec() + 8000
	while Time.get_ticks_msec() < deadline:
		_receiver = WebSocketPeer.new()
		if _receiver.connect_to_url("ws://127.0.0.1:%d" % CODEX_PORT) == OK:
			for tick: int in range(10):
				_receiver.poll()
				if _receiver.get_ready_state() == WebSocketPeer.STATE_OPEN:
					var ready := await _codex("initialize", {"clientInfo": {"name": "codex_app_server_daemon", "version": "1"},
						"capabilities": {"experimentalApi": true}})
					return not ready.is_empty() and _receiver.send_text('{"method":"initialized"}') == OK
				await create_timer(0.05).timeout
	return false


func _hold_turn(thread_id: String) -> bool:
	var active := await _codex("turn/start", {"threadId": thread_id, "input": [{"type": "text", "text": "Fixture keep-alive"}],
		"approvalPolicy": "never"})
	return active.has("turn")


func _close_receiver() -> void:
	if _receiver != null:
		_receiver.close()
		_receiver = null
	if _codex_pid > 0:
		OS.kill(_codex_pid)
		_codex_pid = -1


func _codex(method: String, params: Dictionary) -> Dictionary:
	_sequence += 1
	if _receiver.send_text(JSON.stringify({"method": method, "params": params, "id": _sequence})) != OK:
		return {}
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		_receiver.poll()
		while _receiver.get_available_packet_count() > 0:
			var message: Variant = JSON.parse_string(_receiver.get_packet().get_string_from_utf8())
			if message is Dictionary and message.get("id") == _sequence:
				return message.get("result", {})
		await create_timer(0.02).timeout
	return {}


func _docket(tool: String, args: Dictionary = {}) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 2.0
	root.add_child(http)
	var payload := JSON.stringify({"jsonrpc": "2.0", "method": "tools/call", "id": 1,
		"params": {"name": tool, "arguments": args}})
	if http.request("http://127.0.0.1:%d/mcp" % DESK_PORT, ["Content-Type: application/json"], HTTPClient.METHOD_POST, payload) != OK:
		http.queue_free()
		return {}
	var response: Array = await http.request_completed
	http.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		return {}
	var body: Variant = JSON.parse_string((response[3] as PackedByteArray).get_string_from_utf8())
	if body is Dictionary:
		var content: Array = body.get("result", {}).get("content", [])
		if content.size() == 1:
			var result: Variant = JSON.parse_string(content[0].get("text", ""))
			if result is Dictionary:
				return result
	return {}
