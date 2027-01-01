extends SceneTree
## T1 uses the built Secretary plugin and a real Docket in a disposable profile.

const DESK_PORT := 40317
const PROJECT := "secretary-t1-desk"
const HOST_READY_SECONDS := 20.0

var _docket_pid := -1
var _panel_container: VBoxContainer


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var problem: String = await _observe_board()
	if is_instance_valid(_panel_container):
		_panel_container.queue_free()
		await process_frame
	if _docket_pid > 0:
		OS.kill(_docket_pid)
	if problem.is_empty():
		print("PASS: The mounted board reports groups, recorded ages and incomplete work.")
		print("=== Results: 1 passed, 0 failed ===")
		quit(0)
	else:
		print("FAIL: ", problem)
		print("=== Results: 0 passed, 1 failed ===")
		quit(1)


func _observe_board() -> String:
	var docket_dir := OS.get_environment("SECRETARY_T1_DOCKET_DIR")
	var docket_bin := OS.get_environment("SECRETARY_T1_DOCKET_BIN")
	var candidate := OS.get_environment("SECRETARY_T1_CANDIDATE")
	var profile := OS.get_environment("SECRETARY_T1_PROFILE")
	if profile.is_empty() or OS.get_user_data_dir() != profile:
		return "Run against an explicitly named, isolated Minerva user-data directory."
	if not FileAccess.file_exists(docket_dir.path_join("manifest.json")) or not FileAccess.file_exists(docket_bin):
		return "Supply the isolated Docket package and executable."
	if not FileAccess.file_exists(candidate.path_join("secretary-plugin")):
		return "Build the candidate before running T1."
	var desk_path := profile.path_join(PROJECT + ".dct")
	if FileAccess.file_exists(desk_path):
		return "Use a fresh profile for each T1 run."
	_docket_pid = OS.create_process(docket_bin, [
		"--headless", "--", "serve", "--port", str(DESK_PORT), "--file", desk_path
	])
	if _docket_pid <= 0:
		return "The isolated Docket executable could not start."
	var deadline := Time.get_ticks_msec() + 5000
	var desk_open := false
	while Time.get_ticks_msec() < deadline and not desk_open:
		var projects := await _rpc(DESK_PORT, "docket_project_list")
		for project: Dictionary in projects.get("projects", []):
			desk_open = desk_open or (project.get("name") == PROJECT and project.get("path") == desk_path)
		if not desk_open:
			await create_timer(0.1).timeout
	if not desk_open:
		return "Docket did not report the exact private fixture file."

	var now := int(Time.get_unix_time_from_system())
	var waiting_since := _utc(now - 7800)
	var refreshed := _utc(now - 1200)
	var newer := _utc(now - 4200)
	var fixtures := [
		["Newer decision", newer, ["Reviewer"], true, "A layout is needed", ""],
		["Older decision", refreshed, ["Planner"], true, "A choice is needed", waiting_since],
		["Unassigned layout", newer, [], false, "A planned layout needs an owner", ""],
		["Incomplete sketch", refreshed, [], false, "", ""],
	]
	for fixture: Array in fixtures:
		var body := {
			"why": fixture[4], "who": fixture[2], "needs_owner": fixture[3],
			"waiting_for": "Layout choice" if fixture[3] else "",
			"waiting_since": fixture[5],
			"next_step": "Sketch the layout", "as_of": fixture[1], "written_by": "Fixture coordinator",
			"on_main": true, "installed": false, "released": null
		}
		var created := await _rpc(DESK_PORT, "docket_create", {
			"project": PROJECT, "type": "work_item", "storage": "durable", "tags": ["secretary:work"],
			"title": fixture[0], "description": JSON.stringify(body)
		})
		if not created.has("id"):
			return "Docket could not create the work record: %s" % created

	var host: Node = root.get_node("SingletonObject")
	host.call("initialize_mcp")
	var manager: Object = host.get("plugin_manager")
	deadline = Time.get_ticks_msec() + int(HOST_READY_SECONDS * 1000)
	while manager == null and Time.get_ticks_msec() < deadline:
		await create_timer(0.1).timeout
		manager = host.get("plugin_manager")
	if manager == null:
		return "Minerva did not finish initializing the plugin manager."
	var database: Object = manager.call("get_db")
	for plugin: Array in [["docket", docket_dir], ["secretary", candidate]]:
		# Register only the prebuilt fixtures in the disposable profile.
		if database.call("install", plugin[1].path_join("manifest.json"), "marketplace") == null:
			return "Could not register prebuilt %s." % plugin[0]
		var started: Dictionary = await manager.call("start_plugin", plugin[0])
		if not started.get("ok", false):
			return "Could not start %s: %s" % [plugin[0], started]

	var settings: Object = host.get("plugin_settings_store")
	var preference: Dictionary = settings.call("set_value", "plugin:secretary", "desk_file", desk_path)
	if not preference.get("success", false):
		return "Minerva refused the fixture desk preference."
	_panel_container = VBoxContainer.new()
	root.add_child(_panel_container)
	var scene_host: Script = load("res://Scripts/Services/Plugins/PluginScenePanelHost.gd")
	var board: Control = scene_host.call("instantiate_into", _panel_container, "secretary", "board", null)
	if board == null or not board.has_meta("_minerva_plugin_panel_load_ok"):
		return "The real Secretary panel could not mount."
	var work_list: VBoxContainer = board.get_node("%Work")
	deadline = Time.get_ticks_msec() + 25000
	var names := PackedStringArray()
	var evidence := PackedStringArray()
	var timestamps := PackedStringArray()
	var summaries := PackedStringArray()
	while Time.get_ticks_msec() < deadline and names.size() < 7:
		await create_timer(0.1).timeout
		names.clear()
		evidence.clear()
		timestamps.clear()
		summaries.clear()
		for entry: Node in work_list.get_children():
			if entry is Label and entry.is_visible_in_tree():
				names.append(entry.text)
			elif entry is PanelContainer and entry.is_visible_in_tree():
				var title: Button = entry.get_node("%Title")
				var label: Label = entry.get_node("%Evidence")
				var summary: Label = entry.get_node("%Summary")
				if title.is_visible_in_tree() and label.is_visible_in_tree() and summary.is_visible_in_tree():
					names.append(title.text)
					evidence.append(label.text)
					timestamps.append(label.tooltip_text)
					summaries.append(summary.text)
	var expected := PackedStringArray([
		"Waiting for you", "Older decision", "Newer decision",
		"Nobody on it", "Unassigned layout", "Incomplete", "Incomplete sketch"
	])
	if names != expected:
		return "Unexpected board order or groups: %s" % [names]
	if (not evidence[0].contains("Waiting 2 hours") or not evidence[0].contains("Confirmed 20 minutes ago by Fixture coordinator")
			or not evidence[1].contains("Confirmed 1 hour ago")
			or not _tooltip_time(timestamps[0], "Waiting", now - 7800)
			or not _tooltip_time(timestamps[0], "Confirmed", now - 1200)
			or not _tooltip_time(timestamps[1], "Confirmed", now - 4200)
			or not summaries[0].contains("Layout choice")):
		return "The board did not display the fixture's recorded times and authors: %s" % [evidence]
	return ""


func _tooltip_time(tooltip: String, kind: String, expected: int) -> bool:
	for line: String in tooltip.split("\n"):
		if not line.begins_with(kind + " "):
			continue
		var stamp := line.trim_prefix(kind + " ")
		var offset := stamp.right(6)
		var sign := -1 if offset.begins_with("-") else 1
		var bias := sign * (int(offset.substr(1, 2)) * 3600 + int(offset.right(2)) * 60)
		return Time.get_unix_time_from_datetime_string(stamp.left(19)) - bias == expected
	return false


func _utc(seconds: int) -> String:
	return Time.get_datetime_string_from_unix_time(seconds) + "Z"


func _rpc(port: int, tool: String, arguments: Dictionary = {}) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 2.0
	root.add_child(http)
	var request_body := JSON.stringify({
		"jsonrpc": "2.0", "method": "tools/call", "id": 1,
		"params": {"name": tool, "arguments": arguments}
	})
	var error := http.request("http://127.0.0.1:%d/mcp" % port, ["Content-Type: application/json"],
		HTTPClient.METHOD_POST, request_body)
	if error != OK:
		http.queue_free()
		return {"error": error_string(error)}
	var response: Array = await http.request_completed
	http.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		return {"error": "Docket request failed", "result": response[0], "code": response[1]}
	var reply: Variant = JSON.parse_string((response[3] as PackedByteArray).get_string_from_utf8())
	if reply is Dictionary and reply.get("result", {}).get("content", []).size() == 1:
		var item: Variant = JSON.parse_string(reply["result"]["content"][0]["text"])
		if item is Dictionary:
			return item
	return {"error": "Docket did not send a tool result"}
