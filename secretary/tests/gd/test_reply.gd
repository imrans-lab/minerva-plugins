extends SceneTree
## T2 drives the mounted board against real Docket and a disposable Codex app-server.
const DESK_PORT := 24037
const CODEX_PORT := 24038
const PROVIDER_PORT := 24039
const CLOSED_PORT := 24040
const PROJECT := "secretary-t2-desk"
const ANSWER := "  Use the left layout.\nKeep the second drawing unchanged.  "
var _docket_pid := -1
var _codex_pid := -1
var _panel_host: VBoxContainer
var _receiver: WebSocketPeer
var _pending_provider := TCPServer.new()
var _sequence := 0
var _settings: Object
var _completed := false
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
	var passed := problem.is_empty() and _completed
	print("PASS: The exact reply was saved first, and one retry queued exactly one pointer." if passed else "FAIL: " + problem)
	print("=== Results: %d passed, %d failed ===" % [int(passed), int(not passed)])
	quit(0 if passed else 1)
func _exercise() -> String:
	var profile := OS.get_environment("SECRETARY_T1_PROFILE")
	var docket_dir := OS.get_environment("SECRETARY_T1_DOCKET_DIR")
	var docket_bin := OS.get_environment("SECRETARY_T1_DOCKET_BIN")
	var candidate := OS.get_environment("SECRETARY_T1_CANDIDATE")
	var codex := OS.get_environment("SECRETARY_T2_CODEX")
	var desk_path := profile.path_join(PROJECT + ".dct")
	if profile.is_empty() or OS.get_user_data_dir() != profile or FileAccess.file_exists(desk_path):
		return "Use a fresh, explicitly named isolated profile."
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
	if board == null or not board.has_meta("_minerva_plugin_panel_load_ok"):
		return "Minerva could not mount the prebuilt Secretary panel."
	var send := await _button(board, "Send")
	if send == null:
		return "The unanswered request did not appear on its work row."
	var editor: TextEdit = send.get_parent().get_parent().get_node("Reply")
	editor.text = ANSWER
	editor.text_changed.emit()
	if send.disabled:
		return "The reply button stayed disabled."
	var poll: Timer = board.get_node("%Poll")
	poll.stop()
	var refused := TCPServer.new()
	if refused.listen(CLOSED_PORT, "127.0.0.1") != OK:
		return "The closed-route observer could not start."
	var endpoint := "ws://127.0.0.1:%d" % CODEX_PORT
	var comment_args := {"action": "list", "project": PROJECT, "item_id": request_id}
	_settings.call("set_value", "plugin:secretary", "codex_server", "ws://127.0.0.1:%d" % CLOSED_PORT)
	send.pressed.emit()
	var saved: Array = []
	var attempts := 0
	deadline = Time.get_ticks_msec() + 26000
	while Time.get_ticks_msec() < deadline and saved.size() < 3:
		if refused.is_connection_available():
			var connection := refused.take_connection()
			var checkpoint := await _docket("docket_comment", comment_args)
			var at_attempt: Array = checkpoint.get("comments", [])
			connection.disconnect_from_host()
			if at_attempt.size() < 3:
				attempts += 1
				if at_attempt.is_empty() or at_attempt[0].get("text") != ANSWER:
					return "The first connection arrived before Docket held the exact saved reply."
		var first := await _docket("docket_comment", comment_args)
		saved = first.get("comments", [])
		await create_timer(0.05).timeout
	_settings.call("set_value", "plugin:secretary", "codex_server", "")
	refused.stop()
	if attempts != 1 or saved.size() != 3 or saved[0].get("text") != ANSWER or not str(saved[2].get("text")).ends_with("Saved, not woken"):
		return "The first press did not save the exact reply and make one refused connection."
	if not await _start_receiver(codex):
		return "The same disposable receiver could not reopen."
	var resumed := await _codex("thread/resume", {"threadId": thread_id})
	if resumed.get("thread", {}).get("id") != thread_id or not await _hold_turn(thread_id):
		return "The exact fixture thread could not resume."
	_settings.call("set_value", "plugin:secretary", "codex_server", endpoint)
	var retry := await _button(board, "Retry")
	if retry == null:
		return "The saved reply was unavailable for a single retry."
	retry.pressed.emit()
	deadline = Time.get_ticks_msec() + 26000
	var replies: Array = []
	while Time.get_ticks_msec() < deadline and replies.size() < 5:
		var final := await _docket("docket_comment", comment_args)
		replies = final.get("comments", [])
		await create_timer(0.05).timeout
	var queue := await _codex("thread/queue/list", {"threadId": thread_id})
	var queued: Array = queue.get("data", [])
	if queued.size() != 1 or replies.size() != 5 or replies[0] != saved[0] or not str(replies[4].get("text")).ends_with("Wake sent"):
		return "Expected exactly one queued wake and five comments for the original reply. Got %d queued, %d comments." % [queued.size(), replies.size()]
	var input: Array = queued[0].get("input", [])
	var payload := str(input[0].get("text", "")) if input.size() == 1 else ""
	var pointer: Variant = JSON.parse_string(payload.trim_prefix("This notice comes from the Secretary board, and actions that need the owner's direct approval still require it. Read this Docket request comment: "))
	if not pointer is Dictionary or pointer != {"project": PROJECT, "item_id": request_id, "comment_id": saved[0]["id"]}:
		return "The wake did not carry only the exact saved-reply pointer."
	if FileAccess.get_file_as_bytes(other_path) != other_bytes or FileAccess.file_exists(other_path + ".log"):
		return "The other project received a write."
	var refresh: Button = board.get_node("%Refresh")
	deadline = Time.get_ticks_msec() + 26000
	while refresh.disabled and Time.get_ticks_msec() < deadline:
		await create_timer(0.05).timeout
	_completed = not refresh.disabled
	return "" if _completed else "The board did not finish refreshing before teardown."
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
	_settings = host.get("plugin_settings_store")
	_settings.call("set_value", "plugin:secretary", "desk_file", desk_path)
	_settings.call("set_value", "plugin:secretary", "codex_server", "")
	_panel_host = VBoxContainer.new()
	root.add_child(_panel_host)
	var scene_host: Script = load("res://Scripts/Services/Plugins/PluginScenePanelHost.gd")
	return scene_host.call("instantiate_into", _panel_host, "secretary", "board", null)
func _button(board: Control, name: String) -> Button:
	var deadline := Time.get_ticks_msec() + 18000
	while Time.get_ticks_msec() < deadline:
		for button: Button in board.find_children(name, "Button", true, false):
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
