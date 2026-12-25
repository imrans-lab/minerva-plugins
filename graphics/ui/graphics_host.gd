extends RefCounted
## Stand-ins for services the plugin host will connect in a later batch.

class Unavailable:
	static var _unavailable: AcceptDialog


	static func show(service: String) -> void:
		var tree := Engine.get_main_loop() as SceneTree
		if tree == null:
			return
		if not is_instance_valid(_unavailable):
			_unavailable = AcceptDialog.new()
			_unavailable.title = "Graphics"
			_unavailable.exclusive = false
			tree.root.add_child(_unavailable)
		_unavailable.dialog_text = "%s is not available yet in the Graphics plugin." % service
		if not _unavailable.visible:
			_unavailable.popup_centered()


class ToastStub:
	extends Label
	enum Type { INFO, SUCCESS, WARNING, ERROR }
	static func create(_type: Type, message: String) -> ToastStub:
		var toast := ToastStub.new()
		toast.text = message
		toast.position = Vector2(20, 70)
		toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
		toast.z_index = 100
		return toast

	func _ready() -> void:
		get_tree().create_timer(2.0).timeout.connect(queue_free)


class NoteStub:
	extends Control
	var title := ""
	var uuid := ""
	func get_controls_container() -> Control:
		return null

	static func create_image_note(_title: String, _image: Image) -> NoteStub:
		Unavailable.show("Sending layers to notes")
		return null


class PTT:
	class PTTRequest:
		extends RefCounted
		var target: Control
		var mic_button: BaseButton
		var stop_button: BaseButton


class MediaStub:
	signal pass_image_to_editor(f: String, r: String, i: PackedByteArray)
	signal lock_media_gen_ui(l: bool)
	signal media_gen_request_timeout(r: String)
	func generate_mask_bytes(_i: Image, _c: Color, _n: String) -> PackedByteArray: return PackedByteArray()
	func send_media_gen_request(_p: Dictionary) -> String:
		Unavailable.show("Image generation")
		return ""

	func send_media_edit_request(_p: Dictionary, _b: PackedByteArray, _n := "") -> String:
		Unavailable.show("Generative editing")
		return ""

	func send_media_selective_edit_request(_p: Dictionary, _i: Array) -> String:
		Unavailable.show("Generative editing")
		return ""

	func send_media_flex_request(_p: Dictionary, _i: Array = []) -> String:
		Unavailable.show("Generative composition")
		return ""

	func send_media_flex_request_three_with_pose(_p: Dictionary, _a: Dictionary, _b: Dictionary, _c: PackedByteArray) -> String:
		Unavailable.show("Generative composition")
		return ""


class ClientStub:
	signal connection_established
	signal connection_error
	signal connection_closed
class CoreStub:
	signal http_connection_changed
	var connected := false
	var client := ClientStub.new()
	func has_account_configuration() -> bool: return false
class AttStub:
	func start_ptt(_request: PTT.PTTRequest) -> int:
		Unavailable.show("Push to talk")
		return ERR_UNAVAILABLE
class HostStub:
	signal UpdateUnsavedTabIcon
	const GEN_AI_HIST_FILE_PATH := "user://gen_ai_history.csv"
	var CloudType := -1
	var AtT := AttStub.new()
	var main_scene: Node:
		get:
			var tree := Engine.get_main_loop() as SceneTree
			return tree.root if tree != null else null
	var notes_container = null
	func get_registered_object(_u): return null
	func create_toast_notification(message: String, kind := ToastStub.Type.INFO) -> void:
		if main_scene != null:
			main_scene.add_child(ToastStub.create(kind, message))
const GfxToastNotification = ToastStub
const GfxNote = NoteStub
const GfxAudioToTexts = PTT
static var GfxMediaGen := MediaStub.new()
static var GfxCore := CoreStub.new()
static var GfxSingletonObject := HostStub.new()
const GfxServiceAccountPrompt = PromptStub
class PromptStub:
	static func require_account() -> bool:
		Unavailable.show("Image generation")
		return false
class GfxNoteImageControls:
	extends Control
	var image: Image
	func set_image(_i) -> void: pass
class GfxLayer:
	extends Control
