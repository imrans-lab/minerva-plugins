extends MinervaPluginPanel
const GfxBaseTool = preload("tools/BaseTool.gd")
const GfxBucketTool = preload("tools/BucketTool.gd")
const GfxDrawingTool = preload("tools/DrawingTool.gd")
const GfxEraserTool = preload("tools/EraserTool.gd")
const GfxEyedropperTool = preload("tools/EyedropperTool.gd")
const GfxGraphicsEditorUndo = preload("GraphicsEditorUndo.gd")
const GfxLassoSelectTool = preload("tools/LassoSelectTool.gd")
const GfxLayerCard = preload("LayerCard.gd")
const GfxLayerV2 = preload("LayerV2.gd")
const GfxLayersContainer = preload("LayersContainer.gd")
const GfxMagicWandTool = preload("tools/MagicWandTool.gd")
const GfxPanTool = preload("tools/PanTool.gd")
const GfxPersistentWindow = preload("PersistentWindow.gd")
const GfxRectangleSelectTool = preload("tools/RectangleSelectTool.gd")
const GfxRenderViewRect = preload("render_view_control.gd")
const GfxRenderViewTool = preload("tools/RenderViewTool.gd")
const GfxSelectTool = preload("tools/SelectTool.gd")
const GfxSmudgeTool = preload("tools/SmudgeTool.gd")
const GfxSpeechBubbleTool = preload("tools/SpeechBubbleTool.gd")
const GfxTransformTool = preload("tools/TransformTool.gd")

signal active_tool_changed(tool_: GfxBaseTool)
@warning_ignore("unused_signal")
signal active_layer_changed(layer: GfxLayerV2)
signal active_layer_is_mask_layer(is_mask_layer: bool)
signal active_layer_is_control_layer(is_control_layer: bool)

signal compose_progress_updated(progress: float)
signal compose_finished(image: Image)
signal delete_layer(layer: GfxLayerV2)
signal selection_changed()
signal _picture_generation_settled(job: String, result: Dictionary)
const GfxGraphicsPicture = preload("GraphicsPicture.gd")
const GfxGraphicsProjectState = preload("GraphicsProjectState.gd")
const GfxGraphicsProjectRestore = preload("GraphicsProjectRestore.gd")
var _retained_legacy_source: Variant
const DATA_DIRECTORY := "user://plugins/data/graphics"
const HISTORY_PATH := DATA_DIRECTORY + "/gen_ai_history.csv"
static var _active_picture_jobs: Dictionary = {}
var _replacing_document := false
var _panel_key := ""
var _loaded_once := false
var _data_directory := ""
var _request_number := 0
var _image_note_payload: Dictionary = {}

@export_category("Editor Canvas parameters")
@export_range(0.01, 0.9) var MIN_ZOOM: = 0.07
@export_range(1.1, 4.0) var MAX_ZOOM: = 2.5
@export var ZOOM_INCREMENT: = 1.05
@export var ZOOM_DECREMENT: = 0.95
@export_range(1.03, 2.0) var PAN_FACTOR: = 1.25

@onready var layers_container: GfxLayersContainer = %LayersContainer
@onready var selection_overlay: Control = %SelectionOverlay  # SelectionOverlay type causes circular dependency
@onready var pose_editor_window: Window = %PoseEditorWindow
@onready var pose_editor_panel: Control = %PoseEditorPanel  # PoseEditorPanel type - avoid circular ref
@onready var pose_texture_rect: TextureRect = %PoseTexture  # TextureRect displaying pose viewport
@onready var layer_cards_container: Control = %LayerCardsContainer
@onready var tool_options_container: Control = %ToolOptionsContainer
@onready var layer_cards_popup_panel: Window = %LayerCardsPopupPanel
@onready var layer_cards_toggle_button: Button = %LayerCardsButton
@onready var layer_cards_panel_container: PanelContainer = %LayerCardsPanelContainer

@onready var message_window: GfxPersistentWindow = %MessageWindow
@onready var message_title: Label = %MessageTitle
@onready var message_content: Label = %MessageContent

@onready var progress_window: GfxPersistentWindow = %ProgressWindow
@onready var progress_window_bar: ProgressBar = %ProgressBar
@onready var progress_window_label: Label = %ProgressLabel
@onready var input_area_camera: Camera2D = %InputAreaCamera

## Latest pointer position in LayersContainer-local space, captured from the input
## EVENT (pen-correct) rather than get_local_mouse_position() (which returns the OS
## cursor — a pen never moves it). Tools should read this instead of polling the mouse.
var last_pointer_pos: Vector2 = Vector2.ZERO

@onready var _tools_option_button: OptionButton = %ToolsOptionButton
@onready var ai_action_label: Label = %AIActionLabel
#region tool options containers
@onready var _brush_options_container: Control = %BrushOptions
@onready var _smudge_options_container: Control = %SmudgeOptions
@onready var _bucket_options_container: Control = %BucketOptions
@onready var _eraser_options_container: Control = %EraserOptions
@onready var _speech_bubble_options: Control = %SpeechBubbleOptions
@onready var _selection_options_container: Control = %SelectionOptions
@onready var _text_options_container: Control = %TextOptions
@onready var _rectangle_options_container: Control = %RectangleOptions
@onready var _ellipse_options_container: Control = %EllipseOptions
@onready var _diagram_shape_options_container: Control = %DiagramShapeOptions
@onready var _connector_options_container: Control = %ConnectorOptions
@onready var selection_indicator_button: MenuButton = %SelectionIndicatorButton
@onready var selection_mode_label: Label = %SelectionModeLabel

@onready var drawing_tool: GfxDrawingTool = %DrawingTool
@onready var smudge_tool: GfxSmudgeTool = %SmudgeTool
@onready var bucket_tool: GfxBucketTool = %BucketTool
@onready var pan_tool: GfxPanTool = %PanTool
@onready var eraser_tool: GfxEraserTool = %EraserTool
@onready var transform_tool: GfxTransformTool = %TransformTool
@onready var speech_bubble_tool: GfxSpeechBubbleTool = %SpeechBubbleTool
@onready var render_view_tool: GfxRenderViewTool = %RenderViewTool
@onready var eyedropper_tool: GfxEyedropperTool = %EyedropperTool
@onready var magic_wand_tool: GfxMagicWandTool = %MagicWandTool
@onready var rectangle_select_tool: GfxRectangleSelectTool = %RectangleSelectTool
@onready var lasso_select_tool: GfxLassoSelectTool = %LassoSelectTool
@onready var pose_editor_tool = %PoseEditorTool  # PoseEditorTool type - avoid circular ref
@onready var text_tool = %TextTool  # TextTool type - avoid circular ref
@onready var select_tool = %SelectTool  # SelectTool type - avoid circular ref
@onready var rectangle_tool = %RectangleTool  # RectangleTool type - avoid circular ref
@onready var ellipse_tool = %EllipseTool  # EllipseTool type - avoid circular ref
@onready var diagram_shape_tool = %DiagramShapeTool  # DiagramShapeTool type - avoid circular ref
@onready var connector_tool = %ConnectorTool  # ConnectorTool type - avoid circular ref


@onready var tool_options_mapping: = {
	drawing_tool: _brush_options_container,
	smudge_tool: _smudge_options_container,
	bucket_tool: _bucket_options_container,
	eraser_tool: _eraser_options_container,
	speech_bubble_tool: _speech_bubble_options,
	eyedropper_tool: _brush_options_container,
	magic_wand_tool: _selection_options_container,
	rectangle_select_tool: _selection_options_container,
	lasso_select_tool: _selection_options_container,
	text_tool: _text_options_container,
	rectangle_tool: _rectangle_options_container,
	ellipse_tool: _ellipse_options_container,
	diagram_shape_tool: _diagram_shape_options_container,
	connector_tool: _connector_options_container,
}

@onready var image_gen_window: Window = %ImageGenWindow
@onready var prompt_text_edit: TextEdit = %PromptTextEdit
@onready var send_prompt_button: Button = %SendPromptButton
@onready var negative_text_edit: TextEdit = %NegativeTextEdit
@onready var image_width_option_button: OptionButton = %ImageWidthOptionButton
@onready var advanced_settings_check_button: CheckButton = %AdvancedSettingsCheckButton
@onready var advanced_settings_container: VBoxContainer = %AdvancedSettingsContainer
@onready var prompt_button: Button = %PromptButton
@onready var steps_spin_box: SpinBox = %StepsSpinBox
@onready var cfg_spin_box: SpinBox = %CFGSpinBox
@onready var denoise_spin_box: SpinBox = %DenoiseSpinBox
@onready var denoise_container: HBoxContainer = %DenoiseContainer
@onready var seed_line_edit: LineEdit = %SeedLineEdit
@onready var workflow_option_button: OptionButton = %WorkflowOptionButton

@onready var image_1_texture_rect: TextureRect = %Image1TextureRect
@onready var load_image_1_button: Button = %LoadImage1Button
@onready var pick_image_1_button: Button = %PickImage1Button
@onready var pose_editor_image_1_button: Button = %PoseEditorImage1Button
@onready var image_2_texture_rect: TextureRect = %Image2TextureRect
@onready var load_image_2_button: Button = %LoadImage2Button
@onready var pick_image_2_button: Button = %PickImage2Button
@onready var pose_editor_image_2_button: Button = %PoseEditorImage2Button
@onready var image_3_texture_rect: TextureRect = %Image3TextureRect
@onready var load_image_3_button: Button = %LoadImage3Button
@onready var pick_image_3_button: Button = %PickImage3Button
@onready var pose_editor_image_3_button: Button = %PoseEditorImage3Button

@onready var mask_color_option_button: OptionButton = %MaskColorOptionButton
@onready var color_picker_button: ColorPickerButton = %ColorPickerButton
@onready var mask_layer_cards_container: VBoxContainer = %MaskLayerCardsContainer
@onready var control_layer_cards_container: VBoxContainer = %ControlLayerCardsContainer
@onready var image_gen_panel_container: PanelContainer = %ImageGenPanelContainer
@onready var tool_size_v_slider: VSlider = %ToolSizeVSlider
@onready var copy_layer_button: Button = %CopyLayerButton
@onready var merge_layers_button: Button = %MergeLayersButton
@onready var delete_layer_button: Button = %DeleteLayerButton
@onready var positive_prompt_mic_button: Button = %PositivePromptMicButton
@onready var negative_prompt_mic_button: Button = %NegativePromptMicButton
@onready var mask_container: HBoxContainer = %MaskContainer
@onready var top_of_layers_container: HBoxContainer = %TopOfLayersContainer
@onready var send_action_button: Button = %SendActionButton
@onready var edit_img_button: Button = %EditImgButton
@onready var send_mask_edit_button: Button = %SendMaskEditButton
@onready var three_image_workflow_button: Button = %ThreeImageWorkflowButton



@onready var full_size_ai_container: MarginContainer = %FullSizeAIContainer
@onready var full_size_layers_container: MarginContainer = %FullSizeLayersContainer
@onready var dock_panel_container: MarginContainer = %DockPanelContainer

@onready var dock_split_container: VSplitContainer = %DockSplitContainer
@onready var render_view_control: GfxRenderViewRect = %RenderViewControl
@onready var connection_label: Label = %ConnectionLabel
@onready var drawing_area_sub_viewport: SubViewport = %DrawingAreaSubViewport

#endregion

const DEFAULT_IMAGE_GEN_RES: int = 1024 # The total number of pixels must be divisible by 64
const MAX_IMAGE_GEN_RES: int = 2048
const MIN_IMAGE_RES: int = 64

# Workflow selection for image generation
enum Workflow { Z_TURBO, QWEN, QWEN_2511_FLEX }
const WORKFLOW_TOPICS: Dictionary = {
	Workflow.Z_TURBO: "media_gen/z_turbo_image_generate",
	Workflow.QWEN: "media_gen/image_generation",
	Workflow.QWEN_2511_FLEX: "media_gen/qwen_2511_flex"
}
const WORKFLOW_DEFAULT_STEPS: Dictionary = {
	Workflow.Z_TURBO: 9,
	Workflow.QWEN: 8,
	Workflow.QWEN_2511_FLEX: 4
}
var current_workflow: Workflow = Workflow.Z_TURBO

#region AI Capabilities Registry (for MCP tools)

## Model metadata mapping - keyed by topic for lookup from Core discovery
## This provides fallback/default metadata when Core doesn't provide it
const MODEL_METADATA: Dictionary = {
	"media_gen/z_turbo_image_generate": {
		"id": "z_turbo",
		"name": "Z-Turbo",
		"default_steps": 9,
		"default_cfg": 1.0,
		"default_denoise": 0.75,
		"supports_edit": false,
		"supports_mask": false,
		"supports_compose": false
	},
	"media_gen/image_generation": {
		"id": "qwen",
		"name": "Qwen",
		"default_steps": 8,
		"default_cfg": 1.0,
		"default_denoise": 0.75,
		"supports_edit": true,
		"supports_mask": true,
		"supports_compose": false
	},
	"media_gen/qwen_2511_flex": {
		"id": "qwen_2511_flex",
		"name": "Qwen 2511 Flex",
		"default_steps": 4,
		"default_cfg": 1.0,
		"default_denoise": 0.85,
		"supports_edit": true,
		"supports_mask": false,
		"supports_compose": true
	}
}

## Registered AI models for MCP tools
## Each: {id, name, topic, default_steps, supports_actions: ["create", "edit", "mask_edit"]}
var ai_models: Array[Dictionary] = []

## Available AI actions
const AI_ACTIONS: Array[Dictionary] = [
	{"id": "create", "name": "Create Image", "requires_layer": false, "requires_mask": false},
	{"id": "edit", "name": "Edit Image", "requires_layer": true, "requires_mask": false},
	{"id": "mask_edit", "name": "Mask Inpaint", "requires_layer": true, "requires_mask": true},
	{"id": "compose_2", "name": "Compose 2 Images", "requires_layers": 2, "requires_mask": false},
	{"id": "compose_3", "name": "Compose 3 Images", "requires_layers": 3, "requires_mask": false},
	{"id": "compose_3_with_pose", "name": "Compose 2 + Pose", "requires_layers": 2, "requires_mask": false}
]

## Initialize AI models from local metadata (called on _ready)
func _init_ai_models() -> void:
	ai_models.clear()
	for topic in MODEL_METADATA:
		var meta: Dictionary = MODEL_METADATA[topic]
		var supports_actions: Array[String] = ["create"]
		if meta.get("supports_edit", false):
			supports_actions.append("edit")
		if meta.get("supports_mask", false):
			supports_actions.append("mask_edit")
		if meta.get("supports_compose", false):
			supports_actions.append("compose_2")
			supports_actions.append("compose_3")
			supports_actions.append("compose_3_with_pose")

		ai_models.append({
			"id": meta["id"],
			"name": meta["name"],
			"topic": topic,
			"default_steps": meta["default_steps"],
			"default_cfg": meta.get("default_cfg", 1.0),
			"default_denoise": meta.get("default_denoise", 0.75),
			"supports_actions": supports_actions
		})


## Get AI capabilities for MCP tools
func get_ai_capabilities() -> Dictionary:
	return {
		"success": true,
		"models": ai_models,
		"actions": AI_ACTIONS,
		"parameters": {
			"width": {"min": MIN_IMAGE_RES, "max": MAX_IMAGE_GEN_RES, "default": DEFAULT_IMAGE_GEN_RES, "step": 64},
			"height": {"min": MIN_IMAGE_RES, "max": MAX_IMAGE_GEN_RES, "default": DEFAULT_IMAGE_GEN_RES, "step": 64},
			"steps": {"min": 1, "max": 50},
			"cfg": {"min": 1.0, "max": 20.0, "default": 7.0},
			"denoise": {"min": 0.0, "max": 1.0, "default": 0.75}
		},
		"layers": _get_layers_info()
	}


## Get layer information for capabilities response
func _get_layers_info() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for layer in layers:
		var type_name: String
		match layer.type:
			GfxLayerV2.Type.IMAGE:
				type_name = "image"
			GfxLayerV2.Type.MASK:
				type_name = "mask"
			GfxLayerV2.Type.CONTROL:
				type_name = "control"
			_:
				type_name = "unknown"
		result.append({
			"name": layer.layer_title,
			"type": type_name
		})
	return result


## Find a model by its ID
func _find_model_by_id(model_id: String) -> Dictionary:
	for model in ai_models:
		if model["id"] == model_id:
			return model
	return {}


## Find a layer by name
func _find_layer_by_name(layer_name: String) -> GfxLayerV2:
	for layer in layers:
		if layer.layer_title == layer_name:
			return layer
	return null


## Execute an AI action (called by MCP tools)
func execute_ai_action(params: Dictionary, admission: Callable = Callable()) -> Dictionary:
	var model_id: String = params.get("model", "")
	var action_id: String = params.get("action", "")
	var prompt: String = params.get("prompt", "")
	for key: String in ["source_layer", "mask_layer", "image1_layer", "image2_layer", "image3_layer"]:
		var layer_name: String = params.get(key, "")
		if layer_name.is_empty():
			continue
		var matches := 0
		for layer: GfxLayerV2 in layers:
			if layer.layer_title == layer_name:
				matches += 1
		if matches > 1:
			return {"success": false, "error_code": "ambiguous_layer",
				"error": "Several layers are named '%s'. Rename them before using %s." % [layer_name, key]}

	# Validate prompt
	if prompt.is_empty():
		return {"error": "Prompt is required", "success": false}

	# Validate model exists
	var model: Dictionary = _find_model_by_id(model_id)
	if model.is_empty():
		return {"error": "Unknown model: %s" % model_id, "success": false}

	# Validate action supported by model
	if action_id not in model["supports_actions"]:
		return {"error": "Model '%s' doesn't support action '%s'" % [model_id, action_id], "success": false}

	# Build generation params
	var gen_params: Dictionary = {
		"positive_prompt": prompt,
		"negative_prompt": params.get("negative_prompt", ""),
		"width": params.get("width", DEFAULT_IMAGE_GEN_RES),
		"height": params.get("height", DEFAULT_IMAGE_GEN_RES),
		"steps": params.get("steps", model["default_steps"]),
		"cfg": params.get("cfg", model.get("default_cfg", 1.0)),
		"denoise": params.get("denoise", model.get("default_denoise", 0.75)),
		"topic": model["topic"]
	}
	if admission.is_valid():
		gen_params["_graphics_iteration_admission"] = admission

	# Route to flex handler for qwen_2511_flex model
	if model_id == "qwen_2511_flex":
		return _execute_flex_action(action_id, gen_params, params)

	# Route to appropriate handler based on action
	match action_id:
		"create":
			var topic: String = model["topic"]
			return _queue_generation(topic.get_file(), gen_params, [])

		"edit":
			var source_layer_name: String = params.get("source_layer", "")
			var source_layer: GfxLayerV2 = _find_layer_by_name(source_layer_name)
			if not source_layer:
				return {"error": "Source layer not found: %s" % source_layer_name, "success": false}
			if source_layer.type != GfxLayerV2.Type.IMAGE:
				return {"error": "Source layer must be an image layer", "success": false}

			# Get image buffer from layer
			var image_buffer: PackedByteArray = source_layer.image.save_png_to_buffer()
			return _queue_generation("image_editing", gen_params, [
				{"filename": "input_image.png", "buffer": image_buffer, "role": "image"},
			])

		"mask_edit":
			var source_layer_name: String = params.get("source_layer", "")
			var mask_layer_name: String = params.get("mask_layer", "")

			var source_layer: GfxLayerV2 = _find_layer_by_name(source_layer_name)
			if not source_layer:
				return {"error": "Source layer not found: %s" % source_layer_name, "success": false}
			if source_layer.type != GfxLayerV2.Type.IMAGE:
				return {"error": "Source layer must be an image layer", "success": false}

			var mask_layer: GfxLayerV2 = _find_layer_by_name(mask_layer_name)
			if not mask_layer:
				return {"error": "Mask layer not found: %s" % mask_layer_name, "success": false}
			if mask_layer.type != GfxLayerV2.Type.MASK:
				return {"error": "Mask layer must be a mask layer", "success": false}

			# Get image and mask buffers
			var image_buffer: PackedByteArray = source_layer.image.save_png_to_buffer()
			var mask_buffer: PackedByteArray = _mask_png(mask_layer.image)

			gen_params["mask_channel"] = mask_layer.mask_color_name
			return _queue_generation("image_selective_editing", gen_params, [
				{"filename": "input_image.png", "buffer": image_buffer, "role": "image"},
				{"filename": "mask.png", "buffer": mask_buffer, "role": "mask"},
			])

	return {"error": "Unknown action: %s" % action_id, "success": false}


## Build boolean switches for flex workflow based on action type
## Returns dictionary with use_empty_latent, use_empty_image1, use_empty_image2, use_empty_image3
func _build_flex_switches(action_id: String) -> Dictionary:
	match action_id:
		"create":  # All true = generate from noise
			return {
				"use_empty_latent": true,
				"use_empty_image1": true,
				"use_empty_image2": true,
				"use_empty_image3": true
			}
		"edit":  # Edit image1 (use it as latent basis)
			return {
				"use_empty_latent": false,
				"use_empty_image1": false,
				"use_empty_image2": true,
				"use_empty_image3": true
			}
		"compose_2":  # Combine 2 images
			return {
				"use_empty_latent": true,
				"use_empty_image1": false,
				"use_empty_image2": false,
				"use_empty_image3": true
			}
		"compose_3":  # Combine 3 images
			return {
				"use_empty_latent": true,
				"use_empty_image1": false,
				"use_empty_image2": false,
				"use_empty_image3": false
			}
		"compose_3_with_pose":  # Combine 2 layers + pose as image3
			return {
				"use_empty_latent": true,
				"use_empty_image1": false,
				"use_empty_image2": false,
				"use_empty_image3": false
			}
	# Default to create mode
	return {
		"use_empty_latent": true,
		"use_empty_image1": true,
		"use_empty_image2": true,
		"use_empty_image3": true
	}


## Run flex 2-image composition (image1 + image2). Returns result dict with success, request_id, message or error.
func request_flex_compose_two(gen_params: Dictionary, image1_layer_name: String, image2_layer_name: String) -> Dictionary:
	if image1_layer_name.is_empty():
		return {"error": "image1_layer is required for compose_2", "success": false}
	if image2_layer_name.is_empty():
		return {"error": "image2_layer is required for compose_2", "success": false}
	var image1_layer: GfxLayerV2 = _find_layer_by_name(image1_layer_name)
	var image2_layer: GfxLayerV2 = _find_layer_by_name(image2_layer_name)
	if not image1_layer:
		return {"error": "Image 1 layer not found: %s" % image1_layer_name, "success": false}
	if image1_layer.type != GfxLayerV2.Type.IMAGE:
		return {"error": "Image 1 layer must be an image layer", "success": false}
	if not image2_layer:
		return {"error": "Image 2 layer not found: %s" % image2_layer_name, "success": false}
	if image2_layer.type != GfxLayerV2.Type.IMAGE:
		return {"error": "Image 2 layer must be an image layer", "success": false}
	var switches: Dictionary = _build_flex_switches("compose_2")
	for key in switches:
		gen_params[key] = switches[key]
	var images: Array = [
		{"buffer": image1_layer.image.save_png_to_buffer(), "role": "image1", "filename": "image1.png"},
		{"buffer": image2_layer.image.save_png_to_buffer(), "role": "image2", "filename": "image2.png"}
	]
	return _queue_generation("qwen_2511_flex", gen_params, images)


## Run flex 3-image composition (image1 + image2 + pose editor texture as image3). Returns result dict.
func request_flex_compose_three_with_pose(gen_params: Dictionary, image1_layer_name: String, image2_layer_name: String) -> Dictionary:
	if image1_layer_name.is_empty():
		return {"error": "image1_layer is required for compose_3_with_pose", "success": false}
	if image2_layer_name.is_empty():
		return {"error": "image2_layer is required for compose_3_with_pose", "success": false}
	var layer1: GfxLayerV2 = _find_layer_by_name(image1_layer_name)
	var layer2: GfxLayerV2 = _find_layer_by_name(image2_layer_name)
	if not layer1:
		return {"error": "Image 1 layer not found: %s" % image1_layer_name, "success": false}
	if layer1.type != GfxLayerV2.Type.IMAGE:
		return {"error": "Image 1 must be an image layer", "success": false}
	if not layer2:
		return {"error": "Image 2 layer not found: %s" % image2_layer_name, "success": false}
	if layer2.type != GfxLayerV2.Type.IMAGE and layer2.type != GfxLayerV2.Type.MASK:
		return {"error": "Image 2 must be an image or mask layer", "success": false}
	var pose_buffer: PackedByteArray = PackedByteArray()
	if d_pose_controlller_enabled and pose_editor_panel and pose_editor_panel.pose_texture:
		var pose_image: Image = pose_editor_panel.pose_texture.get_image()
		if pose_image != null and not pose_image.is_empty():
			if pose_image.get_format() != Image.FORMAT_RGBA8:
				pose_image = pose_image.duplicate()
				pose_image.convert(Image.FORMAT_RGBA8)
			pose_buffer = pose_image.save_png_to_buffer()
	if pose_buffer.is_empty():
		return {"error": "Pose required for compose_3_with_pose. Enable pose editor and ensure it has a texture.", "success": false}
	var switches: Dictionary = _build_flex_switches("compose_3_with_pose")
	for key in switches:
		gen_params[key] = switches[key]
	var img1_for_export: Image = layer1.image.duplicate()
	if img1_for_export.get_format() != Image.FORMAT_RGBA8:
		img1_for_export.convert(Image.FORMAT_RGBA8)
	var img2_for_export: Image = layer2.image.duplicate()
	if img2_for_export.get_format() != Image.FORMAT_RGBA8:
		img2_for_export.convert(Image.FORMAT_RGBA8)
	var image1_dict: Dictionary = {"buffer": img1_for_export.save_png_to_buffer(), "role": "image1", "filename": "image1.png"}
	var image2_dict: Dictionary = {"buffer": img2_for_export.save_png_to_buffer(), "role": "image2", "filename": "image2.png"}
	return _queue_generation("qwen_2511_flex", gen_params, [
		image1_dict, image2_dict,
		{"buffer": pose_buffer, "role": "image3", "filename": "pose_control.png"},
	])


## Execute a flex workflow action (qwen_2511_flex)
func _execute_flex_action(action_id: String, gen_params: Dictionary, original_params: Dictionary) -> Dictionary:
	# Build the boolean switches for the action
	var switches: Dictionary = _build_flex_switches(action_id)

	# Merge switches into gen_params
	for key in switches:
		gen_params[key] = switches[key]

	# Build images array based on action
	var images: Array = []

	match action_id:
		"create":
			# No images needed for create
			pass

		"edit":
			# Need image1 from source_layer
			var source_layer_name: String = original_params.get("source_layer", "")
			if source_layer_name.is_empty():
				# Try image1_layer as fallback
				source_layer_name = original_params.get("image1_layer", "")
			var source_layer: GfxLayerV2 = _find_layer_by_name(source_layer_name)
			if not source_layer:
				return {"error": "Source layer not found: %s" % source_layer_name, "success": false}
			if source_layer.type != GfxLayerV2.Type.IMAGE:
				return {"error": "Source layer must be an image layer", "success": false}

			images.append({
				"buffer": source_layer.image.save_png_to_buffer(),
				"role": "image1",
				"filename": "image1.png"
			})

		"compose_2":
			return request_flex_compose_two(gen_params, original_params.get("image1_layer", ""), original_params.get("image2_layer", ""))

		"compose_3":
			# Need image1, image2, and image3
			var image1_name: String = original_params.get("image1_layer", "")
			var image2_name: String = original_params.get("image2_layer", "")
			var image3_name: String = original_params.get("image3_layer", "")

			if image1_name.is_empty():
				return {"error": "image1_layer is required for compose_3", "success": false}
			if image2_name.is_empty():
				return {"error": "image2_layer is required for compose_3", "success": false}
			if image3_name.is_empty():
				return {"error": "image3_layer is required for compose_3", "success": false}

			var image1_layer: GfxLayerV2 = _find_layer_by_name(image1_name)
			var image2_layer: GfxLayerV2 = _find_layer_by_name(image2_name)
			var image3_layer: GfxLayerV2 = _find_layer_by_name(image3_name)

			if not image1_layer:
				return {"error": "Image 1 layer not found: %s" % image1_name, "success": false}
			if image1_layer.type != GfxLayerV2.Type.IMAGE:
				return {"error": "Image 1 layer must be an image layer", "success": false}

			if not image2_layer:
				return {"error": "Image 2 layer not found: %s" % image2_name, "success": false}
			if image2_layer.type != GfxLayerV2.Type.IMAGE:
				return {"error": "Image 2 layer must be an image layer", "success": false}

			if not image3_layer:
				return {"error": "Image 3 layer not found: %s" % image3_name, "success": false}
			if image3_layer.type != GfxLayerV2.Type.IMAGE:
				return {"error": "Image 3 layer must be an image layer", "success": false}

			images.append({
				"buffer": image1_layer.image.save_png_to_buffer(),
				"role": "image1",
				"filename": "image1.png"
			})
			images.append({
				"buffer": image2_layer.image.save_png_to_buffer(),
				"role": "image2",
				"filename": "image2.png"
			})
			images.append({
				"buffer": image3_layer.image.save_png_to_buffer(),
				"role": "image3",
				"filename": "image3.png"
			})

		"compose_3_with_pose":
			return request_flex_compose_three_with_pose(gen_params, original_params.get("image1_layer", ""), original_params.get("image2_layer", ""))

		_:
			return {"error": "Unknown flex action: %s" % action_id, "success": false}

	return _queue_generation("qwen_2511_flex", gen_params, images)


#endregion

var canvas_size: = Vector2i(DEFAULT_IMAGE_GEN_RES, DEFAULT_IMAGE_GEN_RES)

var _custom_cursor: Resource
var _custom_cursor_shape: int = 0  # Control.CursorShape as int
var _custom_cursor_hotspot: Vector2
var _mouse_in_layers_container: bool = false


const COMMANDS_SIZE: = 15
var _command_idx: = -1
var _commands: Array[GfxGraphicsEditorUndo.Command] = []

var layers: Array[GfxLayerV2]

## Array of selected layers, in order in which they were selected
var selected_layers: Array[GfxLayerV2] = []
var selected_mask_layers: Array[GfxLayerV2] = []
var selected_control_layers: Array[GfxLayerV2] = []
var is_active_layer_mask: = false
var is_active_layer_control: = false
var active_layer: GfxLayerV2:
	get:
		if selected_layers.is_empty() and selected_mask_layers.is_empty() and selected_control_layers.is_empty():
			return layers[0] if not layers.is_empty() else null
		if is_active_layer_control:
			return selected_control_layers.get(0) if not selected_control_layers.is_empty() else null
		if is_active_layer_mask:
			return selected_mask_layers.get(0) if not selected_mask_layers.is_empty() else null
		else:
			return selected_layers.get(0) if not selected_layers.is_empty() else null

var last_selected_color: Color = Color.BLACK

# Selection system
var selection_mask: Image = null
var selection_visible: bool = true
var _marching_ants_offset: float = 0.0
var _marching_ants_timer: float = 0.0
const MARCHING_ANTS_SPEED: float = 10.0  # pixels per second
var _selection_is_empty: bool = true  # Cached flag to avoid O(W×H) scan on every pixel check
var _cached_selection_edges: Array[Vector2i] = []  # Cached edge pixels for marching ants
var _edges_cache_valid: bool = false  # Whether edge cache is up to date
var _selection_bbox: Rect2i = Rect2i()  # Bounding box of selection for optimized iteration

var active_tool: GfxBaseTool:
	set(value):
		var previous := active_tool
		active_tool = value
		if previous != null and previous != value:
			if previous == diagram_shape_tool:
				diagram_shape_tool.commit_diagram_text()
			elif previous == select_tool:
				select_tool.commit_diagram_text()
			elif previous == connector_tool:
				connector_tool.commit_connector_text()
			elif previous == text_tool:
				text_tool.commit_for_project_save()
		# reset the cursor here,
		# so it happends before the signal is consumed by selected tool which may change it
		set_custom_cursor(null)
		_set_drag_forward_to_layer(active_tool)
		active_tool_changed.emit(value)

var saved: = true
var _previous_tool_before_eraser: GfxBaseTool = null  # Store tool to return to after eraser mode

var _current_image_gen_request_id: String = ""

func _ready() -> void:
	# Initialize AI models registry for MCP tools
	_init_ai_models()

	# Bind pose preview to its SubViewport in code. Embedding a ViewportTexture in the
	# .tscn fails load-time resolution because SubViewport lives inside an instanced
	# sub-scene (PoseEditorPanel) and isn't addressable when the sub_resource loads.
	var pose_viewport: SubViewport = pose_editor_panel.get_node_or_null("%SubViewport")
	if pose_viewport != null and pose_texture_rect != null:
		pose_texture_rect.texture = pose_viewport.get_texture()

	layer_cards_popup_panel.hide()
	image_gen_window.hide()
	progress_window.hide()
	message_window.hide()
	active_tool_changed.connect(_on_active_tool_changed)
	# Select the Brush tool by default (id 0)
	_select_tool_by_id(0)
	compose_progress_updated.connect(_on_compose_progress)
	compose_finished.connect(_on_compose_complete)
	active_layer_is_mask_layer.connect(_on_active_layer_mask_layer)
	active_layer_is_control_layer.connect(_on_active_layer_control_layer)
	# Connect pen inverted signals
	drawing_tool.pen_inverted_changed.connect(_on_pen_inverted_changed)
	eraser_tool.pen_normal_detected.connect(_on_pen_normal_detected)
	# Connect selection changed signal to update UI
	selection_changed.connect(_on_selection_changed)
	_setup_selection_popup_menu()
	
	var temp_res: = MIN_IMAGE_RES
	var id_to_select: = 0
	var counter: = 0
	while temp_res + 64 <= MAX_IMAGE_GEN_RES:
		var res: = str(temp_res)
		image_width_option_button.add_item(res)
		if temp_res == DEFAULT_IMAGE_GEN_RES:
			id_to_select = counter
		temp_res += 64
		counter += 1
	
	image_width_option_button.select(id_to_select)
	
	delete_layer.connect(_on_delete_layer)
	
	get_viewport().set_embedding_subwindows(false)
	
	# Set up MiniMap ViewportTexture at runtime to avoid export errors
	var viewport_texture := ViewportTexture.new()
	viewport_texture.viewport_path = drawing_area_sub_viewport.get_path()
	
	connection_label.hide()

	input_area_camera.position = layers_container.get_global_rect().get_center()
	input_area_camera.offset = Vector2.ZERO
	
	workflow_option_button.select(0)
	_on_workflow_option_button_item_selected(0)  # Initialize current_workflow to match the selection
	
	response_layout_toggle()
	# Edit button handles both single-image edit and mask (selective) edit; mask button is hidden
	send_mask_edit_button.visible = false
	edit_img_button.tooltip_text = "Edit image (Image 1). If Image 2 is enabled, sends image + mask for selective editing."

	# Position drawing area at top-left of viewport on startup
	call_deferred("_position_view_top_left")

	# Clear custom cursor when mouse leaves the entire graphics editor panel
	mouse_exited.connect(_on_graphics_editor_mouse_exited)

	_replacing_document = true
	setup()
	_replacing_document = false
	graphics_editor_changed.connect(_report_content_change)


func _on_panel_loaded(ctx: Dictionary) -> void:
	_panel_key = str(ctx.get("panel_key", ""))
	_data_directory = ProjectSettings.globalize_path(DATA_DIRECTORY)
	if _loaded_once:
		drawing_area_sub_viewport = %DrawingAreaSubViewport
		for layer: GfxLayerV2 in layers:
			if layer.image != null and not layer.image.is_empty():
				layer.restore_project_image(layer.image, layer.base_image)
		_reset_edit_ui_buttons()
	_loaded_once = true
	if not FileAccess.file_exists(HISTORY_PATH) and FileAccess.file_exists("user://gen_ai_history.csv"):
		DirAccess.copy_absolute("user://gen_ai_history.csv", HISTORY_PATH)
	_collect_kept_pictures.call_deferred()


func _call_panel_service(channel: String, arguments: Dictionary, timeout_ms: int = 10000) -> Dictionary:
	var ipc := get_node_or_null("_MinervaIPC") as MinervaIPC
	if ipc == null:
		return {"success": false, "error_message": "The Graphics panel is disconnected."}
	_request_number += 1
	var reply_id := str(_request_number)
	request.emit(channel, arguments, reply_id)
	return await ipc.await_reply(reply_id, timeout_ms)


func notify(message: String, level: String = "info") -> void:
	await _call_panel_service("capability:host.notify", {"message": message, "level": level})


func _on_panel_unload() -> void:
	var abandoned := _current_image_gen_request_id
	_active_picture_jobs.erase(abandoned)
	_current_image_gen_request_id = ""
	_panel_key = ""
	_picture_generation_settled.emit(abandoned, {
		"success": false, "error": "The Graphics tab closed during generation.",
	})


func handle_tool_with_context(tool_name: String, args: Dictionary,
		context: MCPExecutionContext) -> Dictionary:
	match tool_name:
		"minerva_graphics_get_capabilities":
			return get_ai_capabilities()
		"minerva_graphics_generate":
			var result := execute_ai_action(args)
			if result.get("success", false):
				result["image_visible"] = false
				result["warning"] = "The picture will appear in the Graphics tab. Use iterative generation when the chat needs to evaluate it."
			elif not result.has("error_code"):
				result["error_code"] = "graphics_request_rejected"
			return result
		"minerva_graphics_generate_iterative":
			return await _generate_iterative(args, context)
		"minerva_graphics_export_png":
			return _export_image_layer(args)
	return {}


func _generate_iterative(args: Dictionary, context: MCPExecutionContext) -> Dictionary:
	if context.is_stopped():
		return context.stopped_result()
	var admission: Variant = args.get("_graphics_iteration_admission")
	if not admission is Callable:
		return {"success": false, "error": "Graphics iteration tracking is unavailable."}
	var admit: Callable = admission
	if not admit.is_valid():
		return {"success": false, "error": "Graphics iteration tracking is unavailable."}
	var completion := MCPExecutionContext.Completion.new()
	var settled := func(job: String, result: Dictionary) -> void:
		completion.finish({"request_id": job, "result": result})
	_picture_generation_settled.connect(settled)
	var accepted := execute_ai_action(args, admit)
	if not accepted.get("success", false):
		_picture_generation_settled.disconnect(settled)
		if not accepted.has("error_code"):
			accepted["error_code"] = "graphics_request_rejected"
		return accepted
	var request_id: String = accepted["request_id"]
	var timeout := get_tree().create_timer(context.remaining_seconds(240.0), true, false, true)
	var elapsed := func() -> void: completion.finish({})
	timeout.timeout.connect(elapsed)
	context.lifetime.cancelled.connect(elapsed)
	if not completion.done:
		await completion.finished
	_picture_generation_settled.disconnect(settled)
	context.lifetime.cancelled.disconnect(elapsed)
	if timeout.timeout.is_connected(elapsed):
		timeout.timeout.disconnect(elapsed)
	if context.is_stopped():
		return context.stopped_result()
	if completion.result.get("request_id") != request_id:
		return {"success": false, "request_id": request_id, "error_code": "generation_wait_timeout",
			"error": "Timed out waiting for the picture. The request may still finish in the Graphics tab."}
	var result: Dictionary = completion.result["result"]
	result["request_id"] = request_id
	if result.get("success", false) and context.origin == "internal":
		# The host removes this in-process image before building the tool reply.
		result["_graphics_picture"] = _on_panel_export_image()
	return result


func _export_image_layer(args: Dictionary) -> Dictionary:
	var path: String = args.get("file_path", "")
	if not path.is_absolute_path():
		return {"success": false, "error": "file_path must be absolute."}
	var picked := active_layer
	if picked == null or picked.type != GfxLayerV2.Type.IMAGE or picked.image == null or picked.image.is_empty():
		picked = null
		for layer: GfxLayerV2 in layers:
			if layer.type == GfxLayerV2.Type.IMAGE and layer.image != null and not layer.image.is_empty():
				picked = layer
				break
	if picked == null:
		return {"success": false, "error": "No image layer has pixels to export."}
	var error := picked.image.save_png(path)
	if error != OK:
		return {"success": false, "error": "Could not save PNG: " + error_string(error)}
	var saved_file := FileAccess.open(path, FileAccess.READ)
	if saved_file == null:
		return {"success": false, "error": "The saved PNG could not be read."}
	return {"success": true, "editor_name": args["editor_name"], "file_path": path,
		"layer_name": str(picked.name), "bytes": saved_file.get_length()}


func _new_picture_job() -> String:
	if _data_directory.is_empty():
		return ""
	var id := "%d-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec(), randi()]
	var path := _data_directory.path_join("picture-requests").path_join(id)
	return path if DirAccess.make_dir_recursive_absolute(path) == OK else ""


func _clear_picture_job(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for index: int in range(8):
		var filename := "input-%d.png" % index
		if directory.file_exists(filename):
			directory.remove(filename)
	for filename: String in ["result.png", "result.partial"]:
		if directory.file_exists(filename):
			directory.remove(filename)
	if directory.get_files().is_empty() and directory.get_directories().is_empty():
		DirAccess.remove_absolute(path)


func _is_picture_job_id(job: String) -> bool:
	var parts := job.split("-")
	if parts.size() != 3:
		return false
	for part: String in parts:
		if not part.is_valid_int() or part != str(part.to_int()):
			return false
	return true


func _collect_kept_pictures() -> void:
	if _panel_key.is_empty():
		return
	var jobs := _data_directory.path_join("picture-requests")
	var data_directory := DirAccess.open(_data_directory)
	if data_directory == null or data_directory.is_link("picture-requests") or data_directory.is_link("kept-pictures"):
		return
	var job_directory := DirAccess.open(jobs)
	if job_directory == null:
		return
	var kept := _data_directory.path_join("kept-pictures")
	var count := 0
	for job: String in job_directory.get_directories():
		if not _is_picture_job_id(job) or _active_picture_jobs.has(job) or job_directory.is_link(job):
			continue
		var folder := jobs.path_join(job)
		var source := folder.path_join("result.png")
		var request := DirAccess.open(folder)
		if request == null or request.is_link("result.png") or not request.file_exists("result.png"):
			continue
		var destination := kept.path_join(job + ".png")
		if DirAccess.make_dir_recursive_absolute(kept) != OK or FileAccess.file_exists(destination):
			continue
		if DirAccess.rename_absolute(source, destination) == OK:
			_clear_picture_job(folder)
			count += 1
	if count == 0:
		return

	var message := AcceptDialog.new()
	message.title = "Kept Graphics pictures"
	var summary := "A finished picture was kept in:" if count == 1 else "%d finished pictures were kept in:" % count
	message.dialog_text = summary + "\n" + kept
	message.add_button("Copy folder path", true, "copy")
	message.custom_action.connect(func(action: StringName) -> void:
		if action == &"copy":
			DisplayServer.clipboard_set(kept)
	)
	message.confirmed.connect(message.queue_free)
	message.canceled.connect(message.queue_free)
	add_child(message)
	message.popup_centered()


func _prepare_picture_job(path: String, files: Array) -> Array[Dictionary]:
	var prepared: Array[Dictionary] = []
	for index: int in range(files.size()):
		var input: Dictionary = files[index]
		var buffer: PackedByteArray = input.get("buffer", PackedByteArray())
		var filename := "input-%d.png" % index
		var output := FileAccess.open(path.path_join(filename), FileAccess.WRITE)
		if output == null or buffer.is_empty():
			return []
		output.store_buffer(buffer)
		if output.get_error() != OK:
			return []
		output.close()
		prepared.append({"file": filename, "role": input["role"], "filename": input["filename"]})
	return prepared


func _queue_generation(workflow: String, parameters: Dictionary, files: Array) -> Dictionary:
	if not _current_image_gen_request_id.is_empty():
		var busy_message := "This Graphics tab is still waiting for a picture."
		notify(busy_message, "warning")
		return {"success": false, "error": busy_message}
	if _panel_key.is_empty() or not is_instance_valid(get_node_or_null("_MinervaIPC")):
		return {"success": false, "error_code": "graphics_tab_unavailable", "error": "The Graphics tab is disconnected."}
	var folder := _new_picture_job()
	if folder.is_empty():
		notify("Could not prepare the picture request folder.", "error")
		return {"success": false, "error": "Could not prepare the picture request folder."}
	var params := parameters.duplicate()
	var admit: Callable = params.get("_graphics_iteration_admission", Callable())
	params.erase("_graphics_iteration_admission")
	var inputs := files.duplicate()
	var include_pose := workflow in ["z_turbo_image_generate", "image_generation", "image_editing"]
	if workflow == "qwen_2511_flex":
		include_pose = files.is_empty() or (files.size() == 1 and not params.get("use_empty_latent", true))
	if include_pose:
		inputs.append_array(params.get("files", []))
	params.erase("files")
	params.erase("workflow")
	params.erase("topic")
	if workflow == "image_selective_editing":
		var channel := str(params.get("mask_channel", ""))
		params["mask_channel"] = "alpha" if channel.is_empty() else channel
		params["channel"] = params["mask_channel"]
	var prepared := _prepare_picture_job(folder, inputs)
	if prepared.size() != inputs.size():
		_clear_picture_job(folder)
		notify("Could not prepare an input picture.", "error")
		return {"success": false, "error": "Could not prepare an input picture."}
	if admit.is_valid():
		var refusal: Dictionary = admit.call()
		if not refusal.is_empty():
			_clear_picture_job(folder)
			return refusal
	_current_image_gen_request_id = folder.get_file()
	var job := _current_image_gen_request_id
	_active_picture_jobs[job] = true
	_reset_edit_ui_buttons()
	save_prompt_to_history(str(params.get("positive_prompt", "")), str(params.get("negative_prompt", "")))
	_run_generation(folder, {
		"job": job,
		"data_directory": _data_directory,
		"topic": "media_gen/" + workflow,
		"workflow": workflow,
		"parameters": params,
		"files": prepared,
	})
	return {"success": true, "request_id": job, "message": "Image request started"}


func _run_generation(folder: String, arguments: Dictionary) -> void:
	notify("Sending image request…")
	var response := await _call_panel_service("minerva_graphics_generate_picture_file", arguments, 380000)
	_active_picture_jobs.erase(folder.get_file())
	if _panel_key.is_empty() or _current_image_gen_request_id != folder.get_file() \
			or is_queued_for_deletion() or not is_inside_tree():
		return
	_current_image_gen_request_id = ""
	_reset_edit_ui_buttons()
	var result_path := folder.path_join("result.png")
	if not response.get("success", false):
		var code := str(response.get("error_code", ""))
		var message := str(response.get("error_message", "Graphics could not generate a picture."))
		if code == "output_unavailable" or FileAccess.file_exists(result_path):
			message += "\nRequest folder: " + folder
		elif code in ["invalid_request", "invalid_job", "invalid_image", "image_too_large", "input_cleanup_failed", "busy", "account_unavailable", "account_timeout", "connection_failed", "service_refused", "generation_timeout", "generation_failed", "no_picture", "plugin_not_running"]:
			_clear_picture_job(folder)
		else:
			message = "Graphics lost contact with the backend before it received a result. The picture may have been made and charged for."
		display_message("Graphics", message)
		_picture_generation_settled.emit(folder.get_file(), {"success": false, "error": message,
			"error_code": code if not code.is_empty() else "graphics_backend_unavailable"})
		return

	var picture := Image.new()
	if picture.load(result_path) != OK or picture.is_empty():
		display_message("Graphics", "The generated picture could not be read. The request files are in " + folder)
		_picture_generation_settled.emit(folder.get_file(), {
			"success": false, "error": "The generated picture could not be read.",
		})
		return
	var result: Dictionary = response.get("result", response)
	var filename := str(result.get("filename", "Generated Picture")).get_file()
	_on_panel_insert_image(picture, filename)
	if prompt_text_edit.text == str(arguments.parameters.get("positive_prompt", "")):
		prompt_text_edit.clear()
	_clear_picture_job(folder)
	_picture_generation_settled.emit(folder.get_file(), {"success": true})


func _copy_picture() -> void:
	var result := GfxGraphicsPicture.compose(GfxGraphicsPicture.collect(layers))
	if _report_picture_failure(result):
		return
	var picture: Image = result["image"]
	if picture.is_empty():
		notify("There is no picture to copy.", "warning")
		return
	var folder := _new_picture_job()
	if folder.is_empty():
		notify("Could not prepare the picture for Copy.", "error")
		return
	if picture.save_png(folder.path_join("input-0.png")) != OK:
		_clear_picture_job(folder)
		notify("Could not prepare the picture for Copy.", "error")
		return
	var response := await _call_panel_service("minerva_graphics_copy_picture_file", {
		"job": folder.get_file(),
		"data_directory": _data_directory,
	}, 10000)
	_clear_picture_job(folder)
	if response.get("success", false):
		notify("Copied picture.", "success")
	else:
		notify(str(response.get("error_message", "Graphics could not copy the picture.")), "error")


func _mask_png(source: Image) -> PackedByteArray:
	if source == null or source.is_empty():
		return PackedByteArray()
	var mask := Image.create(source.get_width(), source.get_height(), false, Image.FORMAT_RGBA8)
	mask.fill(Color.BLACK)
	for y: int in range(source.get_height()):
		for x: int in range(source.get_width()):
			if source.get_pixel(x, y).a > 0.0:
				mask.set_pixel(x, y, Color.WHITE)
	return mask.save_png_to_buffer()


func send_layer_to_note(layer: GfxLayerV2, picture: Image, title: String, force_new: bool) -> bool:
	if not _image_note_payload.is_empty():
		notify("Wait for the current layer note to finish.", "warning")
		return false
	_image_note_payload = {"kind": "image", "image": picture.duplicate(), "title": title}
	var arguments := {"editor_name": _panel_key, "title": title}
	if not force_new and not layer.linked_note_uuid.is_empty():
		arguments["uuid"] = layer.linked_note_uuid
	var response := await _call_panel_service("capability:host.notes.create_image", arguments)
	_image_note_payload.clear()
	if not is_inside_tree():
		return false
	if not response.get("success", false):
		notify(str(response.get("error_message", "The layer could not be sent to a note.")), "error")
		return false
	var note: Dictionary = response.get("result", {})
	var uuid := str(note.get("note_uuid", ""))
	if uuid.is_empty():
		notify("The host did not return the layer note.", "error")
		return false
	if is_instance_valid(layer) and not layer.is_queued_for_deletion() and layer.linked_note_uuid != uuid:
		layer.linked_note_uuid = uuid
		mark_content_changed()
	notify(("Updated note: " if note.get("updated", false) else "Sent layer to note: ") + title, "success")
	return true


func _on_panel_create_note_request(ctx: Dictionary) -> Variant:
	if ctx.get("kind") == "image":
		return null if _image_note_payload.is_empty() else _image_note_payload.duplicate()
	var picture := _on_panel_export_image()
	if picture.is_empty():
		return null
	return {"kind": "image", "image": picture}


## Used by layers and tools whose edits do not go through canvas input.
func mark_content_changed() -> void:
	_compose_revision += 1
	_compose_result_expired = true
	saved = false
	graphics_editor_changed.emit()


func _report_content_change() -> void:
	if not _replacing_document:
		content_changed.emit()


func begin_document_replacement() -> void:
	_replacing_document = true
	drawing_tool.discard_stroke()
	eraser_tool.discard_stroke()
	smudge_tool.discard_stroke()
	text_tool.cancel_editing()
	select_tool.cancel_diagram_text()
	diagram_shape_tool.cancel_diagram_text()
	connector_tool.cancel_connector_text()
	dragging = false
	_retained_legacy_source = null
	clear_selection()
	for layer: GfxLayerV2 in layers.duplicate():
		_remove_document_layer(layer)
	_commands.clear()
	_command_idx = -1
	_compose_result_image = null
	_compose_result_expired = true
	_compose_revision += 1


func finish_document_replacement() -> void:
	_replacing_document = false
	_update_active_layer_category()
	saved = true


func _on_panel_open_image(picture: Image, title: String) -> bool:
	if picture == null or picture.is_empty():
		return false
	begin_document_replacement()
	canvas_size = picture.get_size()
	_on_panel_insert_image(picture, title)
	finish_document_replacement()
	return true


func _on_panel_insert_image(picture: Image, title: String) -> bool:
	if picture == null or picture.is_empty():
		return false
	var raster := picture.duplicate() as Image
	raster.convert(Image.FORMAT_RGBA8)
	var layer := GfxLayerV2.create_raster_layer(title, GfxLayerV2.Type.IMAGE)
	add_layer(layer, true, false)
	layer.position = Vector2.ZERO
	layer.size = Vector2(raster.get_size())
	layer.pivot_offset = layer.size / 2
	layer.restore_project_image(raster, raster.duplicate() as Image)
	layer.queue_redraw()
	mark_content_changed()
	return true


func _on_panel_save_request() -> Dictionary:
	text_tool.commit_for_project_save()
	select_tool.commit_diagram_text()
	diagram_shape_tool.commit_diagram_text()
	connector_tool.commit_connector_text()
	var result := GfxGraphicsPicture.compose(GfxGraphicsPicture.collect(layers))
	var preview: Image = result["image"]
	if result.has("error"):
		notify("Saved the Graphics layers without a preview. " + result["error"], "warning")
	elif preview.is_empty():
		preview = Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	return GfxGraphicsProjectState.capture(self, preview, _retained_legacy_source)


func _on_panel_restore_project_state(state: Dictionary) -> bool:
	var version: Variant = state.get("version")
	if not state.has("version"):
		return restore_legacy_project(state.get("legacy_graphics_content", state))
	if version is int or version is float:
		if version == GfxGraphicsProjectState.VERSION:
			return GfxGraphicsProjectState.restore(self, state)
		if version == 1 and state.size() - int(state.get("file_path") is String) == 2:
			var raster := GfxGraphicsProjectRestore.read_png(state.get("layer_png"))
			return _on_panel_open_image(raster, "Picture")
	return false


func restore_legacy_project(content: Variant) -> bool:
	var result := GfxGraphicsProjectRestore.read_legacy(content)
	if result.is_empty():
		return false
	begin_document_replacement()
	GfxGraphicsProjectRestore.apply_legacy(self, result)
	finish_document_replacement()
	var skipped: int = result["skipped"]
	if skipped > 0 or result["damaged"]:
		_retained_legacy_source = content.duplicate(true)
		var details := "Some layer data could not be read."
		if skipped > 0:
			details = "%d saved layers could not be read." % skipped
		notify(details + " The original data will be kept with the project.", "warning")
	return true


func retain_legacy_source(source: Variant) -> void:
	_retained_legacy_source = source


func _on_panel_load_request(state: Dictionary) -> void:
	if not _on_panel_restore_project_state(state):
		display_message("Graphics", "This version could not read the saved Graphics layers.")


func _on_panel_export_image() -> Image:
	var result := GfxGraphicsPicture.compose(GfxGraphicsPicture.collect(layers))
	_report_picture_failure(result)
	return result["image"]


func _report_picture_failure(result: Dictionary) -> bool:
	if not result.has("error"):
		return false
	notify(result["error"], "warning")
	return true


func _on_panel_undo_request() -> bool:
	if _command_idx < 0:
		return false
	undo_command()
	return true


func _on_panel_redo_request() -> bool:
	if _command_idx >= _commands.size() - 1:
		return false
	redo_command()
	return true


func _process(delta: float) -> void:
	# Animate marching ants for selection
	if selection_visible and has_selection():
		_marching_ants_timer += delta
		if _marching_ants_timer >= 0.1:  # Update every 100ms
			_marching_ants_offset = fmod(_marching_ants_offset + 1.0, 8.0)
			_marching_ants_timer = 0.0
			selection_overlay.queue_redraw()

	# Update selection mode label based on modifier keys
	_update_selection_mode_label()


func _update_selection_mode_label() -> void:
	if not selection_mode_label or not _selection_options_container.visible:
		return

	var mode_text: String
	if Input.is_key_pressed(KEY_SHIFT) and Input.is_key_pressed(KEY_ALT):
		mode_text = "Mode: Intersect"
	elif Input.is_key_pressed(KEY_SHIFT):
		mode_text = "Mode: Add"
	elif Input.is_key_pressed(KEY_ALT):
		mode_text = "Mode: Subtract"
	else:
		mode_text = "Mode: Replace"

	if selection_mode_label.text != mode_text:
		selection_mode_label.text = mode_text


func setup(canvas_size_: Vector2i = Vector2i(DEFAULT_IMAGE_GEN_RES, DEFAULT_IMAGE_GEN_RES)) -> void:
	# Create layers in order (first created appears at bottom in visual stack)
	create_new_layer("Background", canvas_size_, Color.WHITE, false)
	create_new_layer("Canvas", canvas_size_, Color.TRANSPARENT, false, true)
	create_new_layer("Drawing", canvas_size_, Color.TRANSPARENT, true)  # Selected by default


func create_new_layer(layer_name: String, dimensions: Vector2i, color: Color = Color.TRANSPARENT, select: = true, locked: = false) -> GfxLayerV2:
	deselect_layers()
	var layer: = GfxLayerV2.create_drawing_layer(layer_name, dimensions, color)
	
	layer.locked = locked

	add_layer(layer, select)

	return layer

func create_new_image_layer(layer_name: String, image: Image, select: = true) -> GfxLayerV2:
	deselect_layers()
	var layer: = GfxLayerV2.create_image_layer(layer_name, image)
	
	add_layer(layer, select)

	return layer


func create_new_mask_layer(layer_name: String, dimensions: Vector2i, color: Color = Color.TRANSPARENT, select: = true, locked: = false) -> GfxLayerV2:
	deselect_layers()
	var layer: = GfxLayerV2.create_mask_layer(layer_name, dimensions, color)
	
	layer.locked = locked

	add_mask_layer(layer, select)

	return layer


func add_mask_layer(layer: GfxLayerV2, select: = true) -> GfxLayerV2:
	_number_new_layer_title(layer)
	layer.tree_exiting.connect(_on_layer_tree_exiting.bind(layer))

	var layer_card: = GfxLayerCard.create(self, layer)

	layer_card.layer_selected.connect(_on_layer_card_selected.bind(layer, layer_card))
	layer_card.layer_deselected.connect(_on_layer_card_deselected.bind(layer, layer_card))
	layer_card.reorder.connect(_on_layer_card_reorder.bind(layer_card))
	layer_card.layer_clicked.connect(_on_layer_card_clicked.bind(layer_card))

	mask_layer_cards_container.add_child(layer_card)
	mask_layer_cards_container.move_child(layer_card, 0)
	layer_card.selected = select

	layers_container.add_child(layer, true)

	layers.append(layer)
	mark_content_changed()

	return layer


func create_new_control_layer(layer_name: String, dimensions: Vector2i, control_type: GfxLayerV2.ControlType = GfxLayerV2.ControlType.POSE, select: = true) -> GfxLayerV2:
	var layer: = GfxLayerV2.create_control_layer(layer_name, dimensions, control_type)

	add_control_layer(layer, select)

	return layer


func add_control_layer(layer: GfxLayerV2, select: = true) -> GfxLayerV2:
	_number_new_layer_title(layer)
	layer.tree_exiting.connect(_on_layer_tree_exiting.bind(layer))

	var layer_card: = GfxLayerCard.create(self, layer)

	layer_card.layer_selected.connect(_on_layer_card_selected.bind(layer, layer_card))
	layer_card.layer_deselected.connect(_on_layer_card_deselected.bind(layer, layer_card))
	layer_card.reorder.connect(_on_layer_card_reorder.bind(layer_card))
	layer_card.layer_clicked.connect(_on_layer_card_clicked.bind(layer_card))

	control_layer_cards_container.add_child(layer_card)
	control_layer_cards_container.move_child(layer_card, 0)
	layer_card.selected = select

	layers_container.add_child(layer, true)

	layers.append(layer)
	mark_content_changed()

	return layer


func add_layer(layer: GfxLayerV2, select: = true, report_change: = true) -> GfxLayerV2:
	_number_new_layer_title(layer)
	layer.tree_exiting.connect(_on_layer_tree_exiting.bind(layer))

	# Invalidate compose cache when new layer is added (needed for iterative generation)
	_compose_result_expired = true

	var layer_card: = GfxLayerCard.create(self, layer)

	layer_card.layer_selected.connect(_on_layer_card_selected.bind(layer, layer_card))
	layer_card.layer_deselected.connect(_on_layer_card_deselected.bind(layer, layer_card))
	layer_card.reorder.connect(_on_layer_card_reorder.bind(layer_card))
	layer_card.layer_clicked.connect(_on_layer_card_clicked.bind(layer_card))

	if layer_cards_container:
		layer_cards_container.add_child(layer_card)
		layer_cards_container.move_child(layer_card, 0)
	layer_card.selected = select
	if layers_container:
		layers_container.add_child(layer, true)

	layers.append(layer)
	if report_change:
		mark_content_changed()
	
	return layer

func _number_new_layer_title(layer: GfxLayerV2) -> void:
	if _replacing_document:
		return
	var title := layer.layer_title
	var number: int = 2
	while _find_layer_by_name(layer.layer_title) != null:
		layer.layer_title = "%s %d" % [title, number]
		number += 1


# Closing a tab detaches its subtree; Undo reattaches the same layers.
func _on_layer_tree_exiting(layer: GfxLayerV2) -> void:
	if layer.is_queued_for_deletion() and layers.has(layer):
		_forget_document_layer(layer)


func _remove_document_layer(layer: GfxLayerV2) -> void:
	text_tool.cancel_editing_layer(layer)
	select_tool.cancel_diagram_text(layer)
	diagram_shape_tool.cancel_diagram_text(layer)
	connector_tool.cancel_connector_text(layer)
	_forget_document_layer(layer)
	var card := layer.get_meta("layer_card") as GfxLayerCard
	if is_instance_valid(card):
		card.get_parent().remove_child(card)
		card.queue_free()
	layers_container.remove_child(layer)
	layer.queue_free()


func _forget_document_layer(layer: GfxLayerV2) -> void:
	layers.erase(layer)
	for index: int in range(_commands.size() - 1, -1, -1):
		if _commands[index].get_target_layer() == layer:
			_commands.remove_at(index)
			if index <= _command_idx:
				_command_idx -= 1
	_deselect_document_layer(layer)


func _deselect_document_layer(layer: GfxLayerV2) -> void:
	selected_layers.erase(layer)
	selected_mask_layers.erase(layer)
	selected_control_layers.erase(layer)
	_update_active_layer_category()


func _update_active_layer_category() -> void:
	if _replacing_document:
		return
	if not selected_control_layers.is_empty():
		active_layer_is_mask_layer.emit(false)
		active_layer_is_control_layer.emit(true)
	else:
		active_layer_is_control_layer.emit(false)
		active_layer_is_mask_layer.emit(not selected_mask_layers.is_empty())


func _on_layer_card_selected(layer: GfxLayerV2, _layer_card: GfxLayerCard) -> void:
	if not selected_layers.has(layer) and layer.type in [GfxLayerV2.Type.DRAWING, GfxLayerV2.Type.IMAGE]:
		selected_layers.append(layer)
	if not selected_mask_layers.has(layer) and layer.type == GfxLayerV2.Type.MASK:
		selected_mask_layers.append(layer)
	if not selected_control_layers.has(layer) and layer.type == GfxLayerV2.Type.CONTROL:
		selected_control_layers.append(layer)
	_update_active_layer_category()


func _on_layer_card_deselected(layer: GfxLayerV2, _layer_card: GfxLayerCard) -> void:
	_deselect_document_layer(layer)


func _on_layer_card_clicked(button_index: int, layer_card: GfxLayerCard):
	if button_index == MOUSE_BUTTON_LEFT:

		if layer_card.layer.locked: return # ignore locked layers
		
		# Check if we're picking a layer for an image texture slot
		if add_image_destination != "":
			# Allow IMAGE, DRAWING; allow MASK when Qwen or Qwen 2511 Flex is selected
			var layer_type_ok: bool = false
			match layer_card.layer.type:
				GfxLayerV2.Type.IMAGE, GfxLayerV2.Type.DRAWING:
					layer_type_ok = true
				GfxLayerV2.Type.MASK:
					layer_type_ok = (current_workflow == Workflow.QWEN or current_workflow == Workflow.QWEN_2511_FLEX)
				_:
					layer_type_ok = false
			if layer_type_ok:
				var layer_image: Image = layer_card.layer.image
				if layer_image == null or layer_image.is_empty():
					display_message("Invalid Layer", "This layer has no image data.")
					return
				match add_image_destination:
					"image1_texture":
						image1_image = layer_image
						image1_layer_type = layer_card.layer.type
						image_1_texture_rect.texture = ImageTexture.create_from_image(layer_image)
						image_1_texture_rect.texture.set_size_override(Vector2i(64, 36))
					"image2_texture":
						image2_image = layer_image
						image2_layer_type = layer_card.layer.type
						if layer_card.layer.type == GfxLayerV2.Type.MASK:
							image2_mask_color_name = layer_card.layer.mask_color_name if not layer_card.layer.mask_color_name.is_empty() else "red"
						image_2_texture_rect.texture = ImageTexture.create_from_image(layer_image)
						image_2_texture_rect.texture.set_size_override(Vector2i(64, 36))
					"image3_texture":
						image3_image = layer_image
						image3_layer_type = layer_card.layer.type
						image_3_texture_rect.texture = ImageTexture.create_from_image(layer_image)
						image_3_texture_rect.texture.set_size_override(Vector2i(64, 36))
				# Clear destination and close popup
				add_image_destination = ""
				layer_cards_popup_panel.hide()
				return
			else:
				if layer_card.layer.type == GfxLayerV2.Type.MASK:
					display_message("Invalid Layer", "Mask layers are only valid when Qwen or Qwen 2511 Flex workflow is selected.")
				else:
					display_message("Invalid Layer", "Please select an image or drawing layer (or mask when Qwen/Qwen 2511 Flex is selected).")
				return

		if Input.is_key_pressed(KEY_CTRL):
			layer_card.selected = not layer_card.selected
		elif layer_card.selected:
			layer_card.selected = false
		else:
			# Deselect other layers in the same category
			match layer_card.layer.type:
				GfxLayerV2.Type.MASK:
					for c: GfxLayerCard in mask_layer_cards_container.get_children():
						c.selected = false
				GfxLayerV2.Type.CONTROL:
					for c: GfxLayerCard in control_layer_cards_container.get_children():
						c.selected = false
				_:  # IMAGE, DRAWING, SPEECH_BUBBLE
					for c: GfxLayerCard in layer_cards_container.get_children():
						c.selected = false
			layer_card.selected = true


func _on_layer_card_reorder(to: int, layer_card: GfxLayerCard):
	reorder_layer(layer_card.layer, to)


func display_message(title: String, content: String):
	message_window.popup_centered()
	message_title.text = title
	message_content.text = content

# FIXME: change this
func export_image(path: String) -> Error:
	
	var image: = await compose_final_image()

	if image.is_empty():
		return ERR_INVALID_DATA

	var error: = image.save_png(path)

	return error

# Helper function to get corners of a rotated layer
func _get_rotated_corners(layer: GfxLayerV2) -> Array[Vector2]:
	var corners: Array[Vector2] = []
	var pivot = layer.pivot_offset
	var pos = layer.position
	var _size = layer.size
	var rotation_rad = layer.rotation
	
	# Calculate the four corners in local space
	var local_corners = [
		Vector2(0, 0) - pivot,           # Top-left
		Vector2(_size.x, 0) - pivot,      # Top-right
		Vector2(_size.x, _size.y) - pivot, # Bottom-right
		Vector2(0, _size.y) - pivot       # Bottom-left
	]
	
	# Transform to global space
	for corner in local_corners:
		# Rotate
		var rotated = corner.rotated(rotation_rad)
		# Translate to global position
		var global_corner = rotated + pivot + pos
		corners.append(global_corner)
	
	return corners

# Convert from global space to layer's local space (accounting for rotation)
func _global_to_layer_space(global_pos: Vector2, layer_pos: Vector2, rotation_rad: float, pivot: Vector2) -> Vector2:
	# Translate to layer's origin
	var relative_pos = global_pos - layer_pos
	# Adjust for pivot point
	relative_pos -= pivot
	# Apply inverse rotation
	relative_pos = relative_pos.rotated(-rotation_rad)
	# Re-adjust for pivot
	relative_pos += pivot
	
	return relative_pos

func set_custom_cursor(image: Resource = null, shape: int = 0, hotspot: Vector2 = Vector2.ZERO):
	_custom_cursor = image
	_custom_cursor_shape = shape
	_custom_cursor_hotspot = hotspot

	if image:
		# Apply cursor globally - don't restrict to container bounds
		# This prevents cursor flickering when pointer moves faster than rendered content
		# (See: Felt Engineering blog on dynamic cursor rotation)
		Input.set_custom_mouse_cursor(image, Input.CURSOR_ARROW, hotspot)
		layers_container.mouse_default_cursor_shape = Control.CURSOR_ARROW
	else:
		# Clear any custom cursor image
		Input.set_custom_mouse_cursor(null)
		# Set the control's default cursor shape directly
		var casted_shape = shape as Control.CursorShape
		layers_container.mouse_default_cursor_shape = casted_shape

func reorder_layer(layer: GfxLayerV2, index: int) -> void:
	var card: Variant = layer.get_meta("layer_card", null)
	if not card is GfxLayerCard:
		push_error("Cannot reorder layer without its card: %s" % layer.name)
		return

	var layer_card: GfxLayerCard = card
	var cards: Node = layer_card.get_parent()
	var old_index: int = layer_card.get_index()
	var new_index: int = clampi(index - int(index > old_index), 0, cards.get_child_count() - 1)
	if old_index == new_index:
		return

	var target := cards.get_child(new_index) as GfxLayerCard
	layers_container.move_child(layer, target.layer.get_index())
	cards.move_child(layer_card, new_index)
	layers.assign(layers_container.get_children().filter(func(node: Node) -> bool: return node is GfxLayerV2))
	_compose_result_expired = true
	saved = false
	graphics_editor_changed.emit()


# Why graphics editor instead of just layers container?
# When using layers container, pan tool acts wierd and i don't know why exactly.
# Control with tools is set to stop the mouse events to accommodate for the below input hadnling
var dragging: = false
var last_mouse_position: Vector2 = Vector2.ZERO

func _on_layers_container_gui_input(event: InputEvent) -> void:
	# Capture the pointer from the EVENT (works for a pen, which never moves the OS
	# cursor) so tools can read editor.last_pointer_pos instead of polling the mouse.
	if event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag:
		last_pointer_pos = event.position
	_gui_input(event)

func _gui_input(event: InputEvent) -> void:
	
	#region Move Canvas
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			if event.is_pressed():
				dragging = true
				last_mouse_position = event.position
				return
			else:
				dragging = false
				return
		
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(event.position, ZOOM_INCREMENT)
			return
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(event.position, ZOOM_DECREMENT)
			return
	if event is InputEventMouseMotion:
		if dragging:
			# Pan all layers together
			var relative = event.position - last_mouse_position
			_pan_canvas(relative)
			last_mouse_position = event.position
			return
	#endregion Move Canvas

	# Handle active tool input
	if active_tool:
		var should_handle = false
		if active_tool in [pan_tool, select_tool, render_view_tool]:
			should_handle = true
		elif selected_layers.any(func(l: GfxLayerV2): return l.is_visible_in_tree()) or selected_mask_layers.any(func(l: GfxLayerV2): return l.is_visible_in_tree()) or selected_control_layers.any(func(l: GfxLayerV2): return l.is_visible_in_tree()):
			# Other tools need visible layers
			should_handle = true

		if should_handle:
			var tool := active_tool
			if tool.handle_input_event(event):
				if tool not in [select_tool, eyedropper_tool, magic_wand_tool, rectangle_select_tool, lasso_select_tool, render_view_tool, diagram_shape_tool]:
					mark_content_changed()
				accept_event()  # Only accept if tool actually handled the event


func _pan_canvas(relative: Vector2) -> void:
	if input_area_camera.zoom.x == 0.0:
		return
	input_area_camera.offset -= relative * PAN_FACTOR * (1 / input_area_camera.zoom.x) 


func _zoom(mouse_position: Vector2, factor: float) -> void:
	if input_area_camera.zoom.x * factor < MIN_ZOOM or input_area_camera.zoom.x * factor > MAX_ZOOM:
		return
	# Get viewport size (the SubViewport that contains the camera)
	var viewport_size = input_area_camera.get_viewport().size
	
	# Mouse position relative to viewport center (camera looks at center by default)
	var mouse_offset = mouse_position - Vector2(viewport_size) / 2.0
	
	# World position under mouse = camera_pos + mouse_offset / zoom
	var world_pos_before = input_area_camera.position + mouse_offset / input_area_camera.zoom
	
	# Apply zoom
	input_area_camera.zoom *= factor
	
	# Adjust camera so world_pos_before stays under mouse
	input_area_camera.position = world_pos_before - mouse_offset / input_area_camera.zoom


signal graphics_editor_changed
func _unhandled_key_input(event: InputEvent) -> void:

	if event.is_action_pressed("ui_undo"):
		undo_command()

	elif event.is_action_pressed("ui_redo"):
		redo_command()

	# Selection keyboard shortcuts
	elif event is InputEventKey and event.pressed:
		_handle_selection_shortcuts(event)


func _handle_selection_shortcuts(event: InputEventKey) -> void:
	# Delete selection contents
	if event.keycode == KEY_DELETE and has_selection():
		delete_selection()
		get_viewport().set_input_as_handled()

	# Select All (Ctrl+A)
	elif event.keycode == KEY_A and event.ctrl_pressed and not event.shift_pressed:
		select_all()
		get_viewport().set_input_as_handled()

	# Deselect (Ctrl+D)
	elif event.keycode == KEY_D and event.ctrl_pressed and not event.shift_pressed:
		clear_selection()
		get_viewport().set_input_as_handled()

	# Invert Selection (Ctrl+Shift+I)
	elif event.keycode == KEY_I and event.ctrl_pressed and event.shift_pressed:
		invert_selection()
		get_viewport().set_input_as_handled()

	# Fill with foreground color (Alt+Backspace)
	elif event.keycode == KEY_BACKSPACE and event.alt_pressed and has_selection():
		fill_selection(last_selected_color)
		get_viewport().set_input_as_handled()


func _draw() -> void:
	# Propagate redraw to selected layers so their textures update when image pixels change
	for layer in selected_layers: layer.queue_redraw()
	for layer in selected_mask_layers: layer.queue_redraw()
	for c: GfxLayerCard in layer_cards_container.get_children():
		c.queue_redraw()
	for c: GfxLayerCard in mask_layer_cards_container.get_children():
		c.queue_redraw()

## Delegates drag handling functions to given layer.[br]
## See [method Control.set_drag_forwarding].
func _set_drag_forward_to_layer(tool_: GfxBaseTool) -> void:
	#return
	if not tool_: return

	var gdd = tool_.get("_get_drag_data")
	print(gdd)
	gdd = gdd if gdd else Callable()

	var cdd = tool_.get("_can_drop_data")
	cdd = cdd if cdd else Callable()

	var dd = tool_.get("_drop_data")
	dd = dd if dd else Callable()
	
	prints(gdd, cdd, dd)

	set_drag_forwarding(gdd, cdd, dd)

func _on_active_tool_changed(tool_: GfxBaseTool) -> void:
	for child in tool_options_container.get_children():
		child.visible = false
	
	var options: Control = tool_options_mapping.get(tool_)

	if options: options.visible = true

func _on_pen_inverted_changed(is_inverted: bool) -> void:
	if is_inverted:
		# Switch to eraser tool when pen is inverted
		if active_tool != eraser_tool:
			_previous_tool_before_eraser = active_tool
			eraser_tool.set_activated_by_pen(true)  # Mark that eraser was activated by pen
			active_tool = eraser_tool
			# Update the UI to show eraser is selected (id 1)
			_select_tool_by_id(1, false)
	else:
		# Switch back to previous tool when pen is normal
		if active_tool == eraser_tool and _previous_tool_before_eraser:
			active_tool = _previous_tool_before_eraser
			# Update UI to show the previous tool
			if _previous_tool_before_eraser == drawing_tool:
				_select_tool_by_id(0, false)  # Brush
			elif _previous_tool_before_eraser == bucket_tool:
				_select_tool_by_id(3, false)  # Bucket
			elif _previous_tool_before_eraser == smudge_tool:
				_select_tool_by_id(2, false)  # Smudge
			_previous_tool_before_eraser = null


func _on_pen_normal_detected() -> void:
	# Called when eraser tool detects pen is no longer inverted
	if active_tool == eraser_tool and _previous_tool_before_eraser:
		active_tool = _previous_tool_before_eraser
		# Update UI to show the previous tool
		if _previous_tool_before_eraser == drawing_tool:
			_select_tool_by_id(0, false)  # Brush
		elif _previous_tool_before_eraser == bucket_tool:
			_select_tool_by_id(3, false)  # Bucket
		elif _previous_tool_before_eraser == smudge_tool:
			_select_tool_by_id(2, false)  # Smudge
		_previous_tool_before_eraser = null

#region Selection System

## Returns true if there is an active, non-empty selection
func has_selection() -> bool:
	return selection_mask != null and not _selection_is_empty

## Update the cached _selection_is_empty flag and bounding box - call this when selection changes
func _update_selection_cache() -> void:
	_edges_cache_valid = false  # Invalidate edges cache too
	if not selection_mask:
		_selection_is_empty = true
		_selection_bbox = Rect2i()
		_cached_selection_edges.clear()
		return

	# Scan to determine if selection is empty and calculate bounding box
	var w = selection_mask.get_width()
	var h = selection_mask.get_height()
	var min_x = w
	var min_y = h
	var max_x = -1
	var max_y = -1
	var found_any = false

	for y in h:
		for x in w:
			if selection_mask.get_pixel(x, y).r > 0.5:
				found_any = true
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)

	if found_any:
		_selection_is_empty = false
		_selection_bbox = Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)
	else:
		_selection_is_empty = true
		_selection_bbox = Rect2i()
		_cached_selection_edges.clear()

## Get cached selection edges for marching ants rendering
func get_selection_edges() -> Array[Vector2i]:
	if _edges_cache_valid:
		return _cached_selection_edges

	_cached_selection_edges.clear()
	if not selection_mask or _selection_is_empty:
		_edges_cache_valid = true
		return _cached_selection_edges

	var w = selection_mask.get_width()
	var h = selection_mask.get_height()

	# Only iterate over bounding box instead of entire image for performance
	var x_start = _selection_bbox.position.x
	var y_start = _selection_bbox.position.y
	var x_end = x_start + _selection_bbox.size.x
	var y_end = y_start + _selection_bbox.size.y

	for y in range(y_start, y_end):
		for x in range(x_start, x_end):
			if selection_mask.get_pixel(x, y).r > 0.5:
				# Check if this is an edge pixel (has unselected neighbor)
				var is_edge = false
				if x == 0 or x == w-1 or y == 0 or y == h-1:
					is_edge = true
				elif selection_mask.get_pixel(x-1, y).r < 0.5 or \
					 selection_mask.get_pixel(x+1, y).r < 0.5 or \
					 selection_mask.get_pixel(x, y-1).r < 0.5 or \
					 selection_mask.get_pixel(x, y+1).r < 0.5:
					is_edge = true
				if is_edge:
					_cached_selection_edges.append(Vector2i(x, y))

	_edges_cache_valid = true
	return _cached_selection_edges

## Create a new selection mask of the given size, filled with black (no selection)
func create_selection_mask(size_: Vector2i) -> void:
	selection_mask = Image.create(size_.x, size_.y, false, Image.FORMAT_L8)
	selection_mask.fill(Color.BLACK)
	_selection_is_empty = true
	_selection_bbox = Rect2i()
	_edges_cache_valid = false
	_cached_selection_edges.clear()

## Clear the current selection (deselect all)
func clear_selection() -> void:
	if selection_mask:
		selection_mask.fill(Color.BLACK)
	_selection_is_empty = true
	_selection_bbox = Rect2i()
	_edges_cache_valid = false
	_cached_selection_edges.clear()
	selection_changed.emit()
	selection_overlay.queue_redraw()

## Select the entire canvas
func select_all() -> void:
	if active_layer and active_layer.image:
		create_selection_mask(active_layer.image.get_size())
		selection_mask.fill(Color.WHITE)
		_selection_is_empty = false
		_edges_cache_valid = false  # Edges need recalculation
		selection_changed.emit()
		queue_redraw()

## Invert the current selection
func invert_selection() -> void:
	if not selection_mask:
		return
	for y in selection_mask.get_height():
		for x in selection_mask.get_width():
			var current = selection_mask.get_pixel(x, y).r
			selection_mask.set_pixel(x, y, Color(1.0 - current, 1.0 - current, 1.0 - current))
	_update_selection_cache()  # Recalculate whether selection is empty
	selection_changed.emit()
	queue_redraw()

## Delete the contents within the selection (make transparent)
func delete_selection() -> void:
	if not has_selection() or not active_layer:
		return
	var command = GfxGraphicsEditorUndo.DrawStrokeCommand.new(active_layer)
	var image = active_layer.image
	for y in selection_mask.get_height():
		for x in selection_mask.get_width():
			if selection_mask.get_pixel(x, y).r > 0.5:
				if x < image.get_width() and y < image.get_height():
					image.set_pixel(x, y, Color.TRANSPARENT)
	command.finalize_stroke()
	execute_command(command)
	active_layer.queue_redraw()
	_compose_result_expired = true
	saved = false
	graphics_editor_changed.emit()

## Fill the selection with the given color
func fill_selection(color: Color) -> void:
	if not has_selection() or not active_layer:
		return
	var command = GfxGraphicsEditorUndo.DrawStrokeCommand.new(active_layer)
	var image = active_layer.image
	for y in selection_mask.get_height():
		for x in selection_mask.get_width():
			if selection_mask.get_pixel(x, y).r > 0.5:
				if x < image.get_width() and y < image.get_height():
					image.set_pixel(x, y, color)
	command.finalize_stroke()
	execute_command(command)
	active_layer.queue_redraw()
	_compose_result_expired = true
	saved = false
	graphics_editor_changed.emit()

## Check if a pixel position is within the selection (for drawing tools)
func is_pixel_selected(x: int, y: int) -> bool:
	if not has_selection():
		return true  # No selection means all pixels are "selected"
	if not selection_mask:
		return true
	if x < 0 or x >= selection_mask.get_width() or y < 0 or y >= selection_mask.get_height():
		return false
	return selection_mask.get_pixel(x, y).r > 0.5

#endregion Selection System

#region LayersCards PopUp panel
func _on_new_layer_button_pressed() -> void:
	create_new_layer("Layer", canvas_size)


func _on_copy_layer_button_pressed() -> void:
	for i: GfxLayerV2 in selected_layers:
		var j: GfxLayerV2 = i.duplicate()
		j.image = i.image.duplicate()
		add_layer(j, false)


func selected_picture_layers() -> Array[GfxLayerV2]:
	var selected: Array[GfxLayerV2] = []
	for card: GfxLayerCard in layer_cards_container.get_children():
		if card.selected and card.layer.visible and not card.layer.is_queued_for_deletion():
			selected.append(card.layer)
	return selected


func merge_selected_picture_layers() -> GfxLayerV2:
	return merge_layers(selected_picture_layers())


func _on_merge_layers_button_pressed() -> void:
	merge_selected_picture_layers()


func _on_delete_layer_button_pressed() -> void:
	for i: GfxLayerCard in layer_cards_container.get_children():
		if i.selected:
			i.delete_layer()

#endregion LayersCards PopUp panel

func _on_brush_tool_button_toggled(toggled_on: bool) -> void:
	active_tool = drawing_tool if toggled_on else null

func _on_bucket_tool_button_toggled(toggled_on:bool) -> void:
	active_tool = bucket_tool if toggled_on else null

func _on_pane_tool_button_toggled(toggled_on:bool) -> void:
	if not toggled_on:
		_select_tool_by_id(13)  # Select tool
		_tools_option_button.grab_focus()
		return

	active_tool = pan_tool if toggled_on else null


func _on_eraser_tool_button_toggled(toggled_on: bool) -> void:
	if toggled_on:
		eraser_tool.set_activated_by_pen(false)  # Mark that eraser was activated manually
		active_tool = eraser_tool
	else:
		active_tool = null


func _on_transform_tool_button_toggled(toggled_on: bool) -> void:
	if not toggled_on:
		_select_tool_by_id(13)  # Select tool
		_tools_option_button.grab_focus()
		return

	active_tool = transform_tool if toggled_on else null


func _on_speech_bubble_tool_button_toggled(toggled_on:bool) -> void:
	active_tool = speech_bubble_tool if toggled_on else null

func _on_smudge_tool_button_toggled(toggled_on: bool) -> void:
	active_tool = smudge_tool if toggled_on else null

func _on_layers_container_mouse_entered() -> void:
	_mouse_in_layers_container = true
	# Cursor is now managed globally, no need to re-apply on container enter

var add_image_destination: = ""
var add_image_fd: FileDialog = null
func image_file_dialog(destination :String) -> void:
	if add_image_fd and add_image_fd.visible:
		return
	if add_image_fd == null:
		add_image_fd = FileDialog.new()
		add_image_fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		add_image_fd.access = FileDialog.ACCESS_FILESYSTEM
		add_image_fd.filters = ["*.png", "*.jpg", "*.jpeg"]
		add_image_fd.size = Vector2(600.0, 500.0) 
	#match source:
		#"tool_options":
			#add_image_destination = "new_layer" # this is for the image to be added as a layer
		#"image1_button":
			#add_image_destination = "image1_texture" # this is for adding the image to image1
		#"image2_button":
			#add_image_destination = "image2_texture" # this is for adding the image to image2
		#"image3_button":
			#add_image_destination = "image3_texture" # this is for adding the image to image3
	add_image_destination = destination
	if not add_image_fd.file_selected.is_connected(_on_file_selected):
		add_image_fd.file_selected.connect(_on_file_selected)
	if add_image_fd.get_parent() == null:
		add_child(add_image_fd)
	add_image_fd.popup_centered()

var image1_image: Image
var image2_image: Image
var image3_image: Image
var image1_layer_type: GfxLayerV2.Type = GfxLayerV2.Type.IMAGE
var image2_layer_type: GfxLayerV2.Type = GfxLayerV2.Type.IMAGE
var image2_mask_color_name: String = "red"
var image3_layer_type: GfxLayerV2.Type = GfxLayerV2.Type.IMAGE


func _on_file_selected(fp: String) -> void:
	var destination := add_image_destination
	add_image_destination = ""
	var image := Image.load_from_file(fp)
	if image == null or image.is_empty():
		display_message("Graphics", "Could not read the selected image.")
		return

	match destination:
		"new_layer":
			var l: = GfxLayerV2.create_image_layer(fp.get_file(), image)
			add_layer(l)
			_select_tool_by_id(13) # reselect the Select tool
		"image1_texture":
			image1_image = image
			image_1_texture_rect.texture = ImageTexture.create_from_image(image)
			image_1_texture_rect.texture.set_size_override(Vector2i(64, 36))
		"image2_texture":
			image2_image = image
			image_2_texture_rect.texture = ImageTexture.create_from_image(image)
			image_2_texture_rect.texture.set_size_override(Vector2i(64, 36))
		"image3_texture":
			image3_image = image
			image_3_texture_rect.texture = ImageTexture.create_from_image(image)
			image_3_texture_rect.texture.set_size_override(Vector2i(64, 36))
	
	add_image_fd.queue_free()
	add_image_fd = null


func _on_layers_container_mouse_exited() -> void:
	_mouse_in_layers_container = false
	# Don't clear cursor on container exit - let tools manage cursor state globally
	# This prevents cursor flickering when pointer moves outside container bounds
	# but is still within the interactive area (e.g., transform handles outside layer)


func _on_graphics_editor_mouse_exited() -> void:
	# Clear custom cursor when leaving the entire graphics editor panel
	# This restores normal cursor when moving to other UI elements
	Input.set_custom_mouse_cursor(null)
	layers_container.mouse_default_cursor_shape = Control.CURSOR_ARROW


func merge_layers(to_merge: Array[GfxLayerV2]) -> GfxLayerV2:
	var visible: Array[GfxLayerV2] = []
	for layer: GfxLayerV2 in to_merge:
		if layer.visible and not layer.is_queued_for_deletion():
			visible.append(layer)
	if visible.size() < 2:
		return visible.front() if not visible.is_empty() else null

	for layer: GfxLayerV2 in layers:
		if layer.type == GfxLayerV2.Type.DIAGRAM_CONNECTOR and not visible.has(layer):
			var source: Variant = layer._source_layer_ref.get_ref() if layer._source_layer_ref else null
			var target: Variant = layer._target_layer_ref.get_ref() if layer._target_layer_ref else null
			if visible.has(source) or visible.has(target):
				notify("Select the connector along with its shapes before merging.", "warning")
				return null
	var result := GfxGraphicsPicture.compose(GfxGraphicsPicture.collect(layers, visible))
	if _report_picture_failure(result):
		return null
	var image: Image = result["image"]
	if image.is_empty():
		return null
	var is_mask := visible[0].type == GfxLayerV2.Type.MASK
	var layer_type := GfxLayerV2.Type.MASK if is_mask else GfxLayerV2.Type.IMAGE
	var title := "Merged Mask Layer" if is_mask else "Merged Layer"
	var merged := GfxLayerV2.create_raster_layer(title, layer_type)
	for layer: GfxLayerV2 in visible:
		_remove_document_layer(layer)
	if is_mask:
		add_mask_layer(merged)
	else:
		add_layer(merged)
	merged.size = Vector2(image.get_size())
	merged.pivot_offset = merged.size / 2
	merged.position = result["position"]
	merged.restore_project_image(image, image.duplicate() as Image)
	notify("Merged Layers", "success")
	return merged


func _show_layer_cards_popup_below_toggle() -> void:
	layer_cards_popup_panel.position = Vector2(
		(
			layer_cards_toggle_button.global_position.x
			- layer_cards_popup_panel.size.x / 2.0
			+ layer_cards_toggle_button.size.x / 2.0
		),
		layer_cards_toggle_button.global_position.y + (layer_cards_toggle_button.size.y * 3.0)
	)
	layer_cards_popup_panel.show()


func _on_layer_cards_button_pressed() -> void:
	if !layer_cards_popup_panel.visible:
		_show_layer_cards_popup_below_toggle()
		if top_of_layers_container:
			top_of_layers_container.hide()
		if send_action_button:
			send_action_button.disabled = true
			send_action_button.hide()
	else:
		layer_cards_popup_panel.hide()


#region Undo
## Stores the executed command in the commands stack.
## The command is treated as completed and ready for undo.
func execute_command(cmd: GfxGraphicsEditorUndo.Command) -> void:
	# if we did execute a undo for some command and now there's a new one
	# delete all the commands after the current index and store the new one
	if _command_idx != _commands.size()-1:
		_commands.resize(_command_idx+1)
	# since this check occurs every time,
	# there must be no more than one command over the limit
	# account for element that will be added
	if _commands.size()+1 > COMMANDS_SIZE:
		_commands.remove_at(0)

	_commands.append(cmd)
	_command_idx = _commands.size()-1


func undo_command() -> void:
	if _command_idx < 0:
		return
	var cmd: = _commands[_command_idx]

	cmd.undo()

	_command_idx -= 1
	mark_content_changed()


func redo_command() -> void:

	if _command_idx == _commands.size()-1:
		return # nothing to redo

	var cmd: = _commands[_command_idx+1]

	cmd.redo()

	_command_idx = clampi(_command_idx+1, 0, _commands.size()-1)
	mark_content_changed()
#endregion


## Selects a tool in the dropdown by its item ID (not position index)
## If _emit_signal is true, also triggers the item_selected signal
func _select_tool_by_id(item_id: int, _emit_signal: bool = true) -> void:
	for i in range(_tools_option_button.item_count):
		if _tools_option_button.get_item_id(i) == item_id:
			_tools_option_button.select(i)
			if _emit_signal:
				_tools_option_button.item_selected.emit(i)
			return


## Enables or disables a tool dropdown item by its ID
func _set_tool_disabled_by_id(item_id: int, disabled: bool) -> void:
	for i in range(_tools_option_button.item_count):
		if _tools_option_button.get_item_id(i) == item_id:
			_tools_option_button.set_item_disabled(i, disabled)
			return


func _on_tools_option_button_item_selected(index: int) -> void:
	# Get the item's ID (not position index) to match against
	var item_id = _tools_option_button.get_item_id(index)
	match item_id:
		0: _on_brush_tool_button_toggled(true)
		1: _on_eraser_tool_button_toggled(true)
		2: _on_smudge_tool_button_toggled(true)
		3: _on_bucket_tool_button_toggled(true)
		4: active_tool = null; image_file_dialog("new_layer")
		5: active_tool = eyedropper_tool
		6: active_tool = magic_wand_tool
		7: active_tool = rectangle_select_tool
		8: active_tool = lasso_select_tool
		9: active_tool = pan_tool
		12: active_tool = text_tool
		13: active_tool = select_tool
		14: active_tool = rectangle_tool
		15: active_tool = ellipse_tool
		16: active_tool = diagram_shape_tool
		17: active_tool = connector_tool
		20: activate_export_region_tool()
		21: _copy_picture()
		_: pass
	

#region Image compose

var _compose_result_image: Image
var _compose_result_expired: = false
var _current_compose_thread: Thread = null
var _compose_revision: int = 0

func _on_compose_progress(progress: float):
	progress_window_bar.set_value_no_signal(progress * 100)

func _on_compose_complete(_image: Image):
	progress_window.hide()


func compose_final_image(show_dialog: = true) -> Image:
	# _compose_result_expired is set to true every time a tool is used
	if _compose_result_image and not _compose_result_expired:
		return _compose_result_image


	if _current_compose_thread != null:
		return Image.new()
	
	if show_dialog:
		# Show progress window
		progress_window.popup_centered()
		progress_window_label.text = "Composing image..."
		progress_window_bar.value = 0
	
	_current_compose_thread = Thread.new()
	_current_compose_thread.start(_compose_image_thread_worker.bind(GfxGraphicsPicture.collect(layers), Rect2(), _compose_revision))
	var image: Image = await compose_finished
	saved = true
	return image


func _compose_image_thread_worker(data: Dictionary, region: Rect2, revision: int) -> void:
	var report := func(progress: float) -> void: call_deferred("_emit_progress", progress)
	var result := GfxGraphicsPicture.compose(data, region, report)
	call_deferred("_on_compose_finished", result, revision, not region.has_area())


func _emit_progress(progress: float):
	compose_progress_updated.emit(progress)

func _on_compose_finished(result: Dictionary, revision: int, full_picture: bool) -> void:
	if _current_compose_thread != null:
		_current_compose_thread.wait_to_finish()
		_current_compose_thread = null
	if revision != _compose_revision:
		compose_finished.emit(Image.new())
		return
	var image: Image = result["image"]
	if not _report_picture_failure(result) and full_picture:
		_compose_result_image = image
		_compose_result_expired = false
	compose_finished.emit(image)


func _exit_tree() -> void:
	if _current_compose_thread != null:
		_current_compose_thread.wait_to_finish()
	_current_compose_thread = null

	if drawing_area_sub_viewport:
		drawing_area_sub_viewport = null

func _on_prompt_button_pressed() -> void:
	if !image_gen_window.visible:
		image_gen_window.position = Vector2(
			(
				prompt_button.global_position.x 
				-image_gen_window.size.x
				+prompt_button.size.x
			),
			prompt_button.global_position.y + 50
		)
		image_gen_window.show()
	else:
		image_gen_window.hide()


func _on_send_prompt_button_pressed() -> void:
	var params := get_params_image_gen()
	if params.is_empty():
		notify("Please enter a prompt for image generation.", "warning")
		return
	if current_workflow == Workflow.QWEN_2511_FLEX:
		params.merge(_build_flex_switches("create"), true)
	var workflow := str(WORKFLOW_TOPICS[current_workflow]).get_file()
	if _queue_generation(workflow, params, []).get("success", false):
		image_gen_window.hide()
		layer_cards_popup_panel.hide()


## Re-enable edit/send UI buttons (modulate and disabled state) after cancel, error, or completion.
func _reset_edit_ui_buttons() -> void:
	send_prompt_button.modulate = Color.WHITE
	var busy := not _current_image_gen_request_id.is_empty()
	send_prompt_button.disabled = busy
	edit_img_button.modulate = Color.WHITE
	edit_img_button.disabled = busy or current_workflow == Workflow.Z_TURBO
	send_mask_edit_button.modulate = Color.WHITE
	send_mask_edit_button.disabled = busy or current_workflow != Workflow.QWEN
	three_image_workflow_button.modulate = Color.WHITE
	three_image_workflow_button.disabled = busy
	send_action_button.disabled = busy


enum AI_REQUEST {
	IMAGE_GEN,
	EDIT_IMAGE,
	MASK_EDIT,
	THREE_IMAGE_COMPOSE  # 2 layers + pose editor as 3rd image
}
var ai_request_type: AI_REQUEST = AI_REQUEST.EDIT_IMAGE

## Edit button: context-aware routing based on image slots and layer types.
## - Image 1 only → single-image edit.
## - Image 1 + mask layer in Image 2 → mask (selective) edit via generate_mask_bytes().
## - Image 1 + image layer in Image 2 → 2-image compose (Qwen 2511 Flex only).
## - Image 1 + Image 2 + Image 3 (all image layers) → 3-image compose (Qwen 2511 Flex only).
func _on_edit_from_texture_rects_pressed() -> void:
	if current_workflow == Workflow.Z_TURBO:
		notify("Choose Qwen or Qwen 2511 Flex for image editing.", "warning")
		return
	if image1_image == null or image1_image.is_empty():
		notify("Choose Image 1 before editing.", "warning")
		return
	var params: Dictionary = get_params_image_gen()
	if params.is_empty():
		notify("Enter a prompt for image editing.", "warning")
		return
	var image_for_export: Image = image1_image.duplicate()
	if image_for_export.get_format() != Image.FORMAT_RGBA8:
		image_for_export.convert(Image.FORMAT_RGBA8)
	var image_buffer: PackedByteArray = image_for_export.save_png_to_buffer()
	if image_buffer.is_empty():
		notify("Could not prepare Image 1.", "error")
		return
	if !seed_line_edit.text.is_empty():
		params["seed"] = seed_line_edit.text

	var has_image2: bool = image2_image != null and not image_2_texture_rect.texture is PlaceholderTexture2D
	var has_image3: bool = image3_image != null and not image_3_texture_rect.texture is PlaceholderTexture2D
	var image2_is_mask: bool = has_image2 and image2_layer_type == GfxLayerV2.Type.MASK

	var queued: Dictionary
	if has_image2 and not image2_is_mask and current_workflow == Workflow.QWEN_2511_FLEX:
		# Compose mode: image2 is an image layer on Qwen 2511 Flex
		var img2_for_export: Image = image2_image.duplicate()
		if img2_for_export.get_format() != Image.FORMAT_RGBA8:
			img2_for_export.convert(Image.FORMAT_RGBA8)
		var images: Array = [
			{"buffer": image_for_export.save_png_to_buffer(), "role": "image1", "filename": "image1.png"},
			{"buffer": img2_for_export.save_png_to_buffer(), "role": "image2", "filename": "image2.png"}
		]
		if has_image3:
			# 3-image compose
			var img3_for_export: Image = image3_image.duplicate()
			if img3_for_export.get_format() != Image.FORMAT_RGBA8:
				img3_for_export.convert(Image.FORMAT_RGBA8)
			images.append({"buffer": img3_for_export.save_png_to_buffer(), "role": "image3", "filename": "image3.png"})
			var switches: Dictionary = _build_flex_switches("compose_3")
			for key in switches:
				params[key] = switches[key]
		else:
			# 2-image compose
			var switches: Dictionary = _build_flex_switches("compose_2")
			for key in switches:
				params[key] = switches[key]
		queued = _queue_generation("qwen_2511_flex", params, images)
	elif has_image2 and image2_is_mask:
		# Mask (selective) edit: process mask through generate_mask_bytes()
		var img2_for_export: Image = image2_image.duplicate()
		if img2_for_export.get_format() != Image.FORMAT_RGBA8:
			img2_for_export.convert(Image.FORMAT_RGBA8)
		var mask_buffer: PackedByteArray = _mask_png(img2_for_export)
		if mask_buffer.is_empty():
			display_message("Error", "Failed to generate mask from Image 2.")
			return
		var images_dir: Array = [
			{"filename": "image1.png", "role": "image", "buffer": image_buffer},
			{"filename": "mask.png", "role": "mask", "buffer": mask_buffer}
		]
		params["mask_channel"] = image2_mask_color_name
		queued = _queue_generation("image_selective_editing", params, images_dir)
	else:
		if current_workflow == Workflow.QWEN_2511_FLEX:
			params.merge(_build_flex_switches("edit"), true)
			queued = _queue_generation("qwen_2511_flex", params, [
				{"filename": "image1.png", "role": "image1", "buffer": image_buffer},
			])
		else:
			queued = _queue_generation("image_editing", params, [
				{"filename": "image1.png", "role": "image", "buffer": image_buffer},
			])
	if queued.get("success", false):
		image_gen_window.hide()

## 3-image compose (Qwen 2511 Flex): build request from Image 1, Image 2, Image 3 texture rects, same as regular Qwen edit flow.
func _on_three_image_compose_from_texture_rects_pressed() -> void:
	if current_workflow != Workflow.QWEN_2511_FLEX:
		return
	var has_img1: bool = image1_image != null and not image1_image.is_empty() and not image_1_texture_rect.texture is PlaceholderTexture2D
	var has_img2: bool = image2_image != null and not image2_image.is_empty() and not image_2_texture_rect.texture is PlaceholderTexture2D
	var has_img3: bool = image3_image != null and not image3_image.is_empty() and not image_3_texture_rect.texture is PlaceholderTexture2D
	if not (has_img1 and has_img2 and has_img3):
		_reset_edit_ui_buttons()
		display_message("Image slots", "Fill Image 1, Image 2, and Image 3 slots for 3-image composition.")
		return
	var params: Dictionary = get_params_image_gen()
	if params.is_empty():
		_reset_edit_ui_buttons()
		display_message("Prompt", "Enter a positive prompt for 3-image composition.")
		return
	if !seed_line_edit.text.is_empty():
		params["seed"] = seed_line_edit.text
	var switches: Dictionary = _build_flex_switches("compose_3_with_pose")
	for key in switches:
		params[key] = switches[key]
	# Export same way as Qwen edit: duplicate, RGBA8, save_png_to_buffer
	var img1_export: Image = image1_image.duplicate()
	if img1_export.get_format() != Image.FORMAT_RGBA8:
		img1_export.convert(Image.FORMAT_RGBA8)
	var img2_export: Image = image2_image.duplicate()
	if img2_export.get_format() != Image.FORMAT_RGBA8:
		img2_export.convert(Image.FORMAT_RGBA8)
	var img3_export: Image = image3_image.duplicate()
	if img3_export.get_format() != Image.FORMAT_RGBA8:
		img3_export.convert(Image.FORMAT_RGBA8)
	var buf1: PackedByteArray = img1_export.save_png_to_buffer()
	var buf2: PackedByteArray = img2_export.save_png_to_buffer()
	var buf3: PackedByteArray = img3_export.save_png_to_buffer()
	if buf1.is_empty() or buf2.is_empty() or buf3.is_empty():
		_reset_edit_ui_buttons()
		display_message("Error", "Failed to convert one or more images to PNG.")
		return
	var images: Array = [
		{"buffer": buf1, "role": "image1", "filename": "image1.png"},
		{"buffer": buf2, "role": "image2", "filename": "image2.png"},
		{"buffer": buf3, "role": "image3", "filename": "image3.png"}
	]
	if _queue_generation("qwen_2511_flex", params, images).get("success", false):
		image_gen_window.hide()
		layer_cards_popup_panel.hide()

# Commented out: previous behavior opened the layer panel to choose a layer, then Send to AI sent the request.
# func _on_edit_button_pressed() -> void:
# 	# Always open layer cards popup so user can select layer(s); send happens when they click Send
# 	edit_img_button.modulate = Color.LIME_GREEN
# 	send_prompt_button.disabled = true
# 	edit_img_button.disabled = true
# 	send_mask_edit_button.disabled = true
# 	if floating_windows_active:
# 		if !layer_cards_popup_panel.visible:
# 			layer_cards_popup_panel.position = Vector2(
# 				(
# 					image_gen_window.position.x 
# 					-layer_cards_popup_panel.size.x/2.0
# 					+ image_gen_window.size.x/2.0
# 				),
# 				image_gen_window.position.y + image_gen_window.size.y + 30
# 			)
# 			if layer_cards_popup_panel.get_child_count() > 0:
# 				layer_cards_popup_panel.show()
# 				layer_cards_popup_panel.borderless = false
# 				if current_workflow == Workflow.QWEN_2511_FLEX and d_pose_controlller_enabled and pose_editor_panel and pose_editor_panel.pose_texture:
# 					ai_action_label.text = "Pick 1 layer to edit, or 2 layers (image + image or image + mask) to compose with pose as image 3"
# 				else:
# 					ai_action_label.text = "Pick an Layer to Send to Edit"
# 				%TopOfLayersContainer.show()
# 				send_action_button.disabled = false
# 				send_action_button.show()
# 			ai_request_type = AI_REQUEST.EDIT_IMAGE
# 		else:
# 			layer_cards_popup_panel.hide()
# 			layer_cards_popup_panel.borderless = true
# 			%TopOfLayersContainer.hide()
# 			send_action_button.disabled = true
# 			send_action_button.hide()
# 			
# 			# Re-enable buttons when toggling popup closed
# 			edit_img_button.modulate = Color.WHITE
# 			edit_img_button.disabled = false
# 			send_prompt_button.disabled = false
# 			send_mask_edit_button.disabled = false
# 	else:
# 		ai_request_type = AI_REQUEST.EDIT_IMAGE
# 		send_action_button.pressed.emit()

func _on_edit_button_pressed() -> void:
	_on_edit_from_texture_rects_pressed()


func _on_edit_img_button_pressed() -> void:
	if ai_request_type == AI_REQUEST.EDIT_IMAGE or ai_request_type == AI_REQUEST.MASK_EDIT:
		_on_edit_from_texture_rects_pressed()
		return
	elif ai_request_type == AI_REQUEST.THREE_IMAGE_COMPOSE:
		# 3-image compose: images come from Image 1, Image 2, Image 3 texture rects (same as Qwen edit flow)
		_on_three_image_compose_from_texture_rects_pressed()
		return


func _on_advanced_settings_check_button_toggled(toggled_on: bool) -> void:
	advanced_settings_container.visible = toggled_on


func get_params_image_gen() -> Dictionary:
	if prompt_text_edit.text.is_empty():
		return {}
	
	var idx: = image_width_option_button.selected
	var image_res: int = image_width_option_button.get_item_text(idx).to_int()
	var params: Dictionary = {
		"positive_prompt": prompt_text_edit.text,
		"negative_prompt": negative_text_edit.text,
		"width": image_res,
		"height": image_res,
		"steps": steps_spin_box.value,
		"cfg": cfg_spin_box.value,
		"denoise": denoise_spin_box.value,
		"topic": WORKFLOW_TOPICS[current_workflow],
	}
	
	# Add pose image from 3D pose editor if enabled
	if d_pose_controlller_enabled and pose_editor_panel:
		var pose_texture: Texture = pose_editor_panel.pose_texture
		if pose_texture != null:
			# Get the image from the viewport texture
			var pose_image: Image = pose_texture.get_image()
			if pose_image != null and not pose_image.is_empty():
				# Ensure image is in RGBA8 format
				if pose_image.get_format() != Image.FORMAT_RGBA8:
					pose_image.convert(Image.FORMAT_RGBA8)
				
				# Convert image to PNG buffer
				var image_buffer: PackedByteArray = pose_image.save_png_to_buffer()
				params["files"] = [{
					"filename": "pose_control.png",
					"role": "control",
					"buffer": image_buffer,
				}]
	
	return params


## Mask button no longer has a separate flow: same as Edit (Edit handles both image and image+mask from texture rects).
func _on_mask_edit_button_pressed() -> void:
	_on_edit_button_pressed()

#region LayersCards Masks PopUp panel
func _on_new_mask_layer_button_pressed() -> void:
	var source: Image = active_layer.original_or_current_image() if active_layer != null else null
	var new_layer_size: Vector2i = source.get_size() if source != null else canvas_size
	create_new_mask_layer("Mask Layer", new_layer_size)
	_on_mask_color_option_button_item_selected(mask_color_option_button.selected)


func _on_delete_mask_layer_button_pressed() -> void:
	for i: GfxLayerCard in mask_layer_cards_container.get_children():
		if i.selected:
			i.delete_layer()


func _on_copy_mask_layer_button_pressed() -> void:
	for i: GfxLayerV2 in selected_mask_layers:
		var j: GfxLayerV2 = i.duplicate()
		j.image = i.image.duplicate()
		add_mask_layer(j, false)


func _on_merge_mask_layers_button_pressed() -> void:
	merge_layers(selected_mask_layers.duplicate())


func _on_new_control_layer_button_pressed() -> void:
	# Deselect other layers
	for c: GfxLayerCard in layer_cards_container.get_children():
		c.selected = false
	for c: GfxLayerCard in mask_layer_cards_container.get_children():
		c.selected = false
	for c: GfxLayerCard in control_layer_cards_container.get_children():
		c.selected = false

	create_new_control_layer("Pose Layer", canvas_size, GfxLayerV2.ControlType.POSE)


func _on_delete_control_layer_button_pressed() -> void:
	for i: GfxLayerCard in control_layer_cards_container.get_children():
		if i.selected:
			i.delete_layer()


func _on_open_pose_editor_button_pressed() -> void:
	# Open the 3D pose editor window
	if pose_editor_window:
		pose_editor_window.show()
		pose_editor_window.grab_focus()


func _on_pose_editor_window_close_requested() -> void:
	if pose_editor_window:
		pose_editor_window.hide()
		add_image_destination = ""


func _on_pose_editor_panel_pose_rendered(image: Image) -> void:
	# Update the active CONTROL layer with the rendered 2D pose image, or image1/2/3 texture slots
	match add_image_destination:
		"new_layer":
			var l: = GfxLayerV2.create_image_layer("Pose Editor", image)
			add_layer(l)
			_select_tool_by_id(13) # reselect the Select tool
		"image1_texture":
			image1_image = image
			image_1_texture_rect.texture = ImageTexture.create_from_image(image)
			image_1_texture_rect.texture.set_size_override(Vector2i(64, 36))
		"image2_texture":
			image2_image = image
			image_2_texture_rect.texture = ImageTexture.create_from_image(image)
			image_2_texture_rect.texture.set_size_override(Vector2i(64, 36))
		"image3_texture":
			image3_image = image
			image_3_texture_rect.texture = ImageTexture.create_from_image(image)
			image_3_texture_rect.texture.set_size_override(Vector2i(64, 36))

#endregion LayersCards Masks PopUp panel

func _on_mask_color_option_button_item_selected(index: int) -> void:
	if active_layer and active_layer.type == active_layer.Type.MASK :
		var mask_color: Color = mask_color_option_button.get_item_icon(index).get_image().get_pixel(0,0)
		color_picker_button.color = mask_color
		active_layer.mask_color = mask_color
		active_layer.mask_color_name = mask_color_option_button.get_item_text(index).to_lower()
		active_layer.lock_color = true


func _on_delete_layer(layer: GfxLayerV2) -> void:
	if layers.has(layer):
		_remove_document_layer(layer)
		mark_content_changed()


func _on_positive_prompt_mic_button_pressed() -> void:
	var err := start_push_to_talk(prompt_text_edit, positive_prompt_mic_button)
	if err != OK:
		notify("Could not dictate into the prompt: " + error_string(err), "error")


func _on_negative_prompt_mic_button_pressed() -> void:
	var err := start_push_to_talk(negative_text_edit, negative_prompt_mic_button)
	if err != OK:
		notify("Could not dictate into the negative prompt: " + error_string(err), "error")


func _on_active_layer_mask_layer(is_mask: bool) -> void:
	is_active_layer_mask = is_mask
	color_picker_button.visible = not is_mask
	mask_container.visible = is_mask
	if is_mask:
		_select_tool_by_id(0)  # Brush (id 0)
		_set_tool_disabled_by_id(2, true)  # Smudge
		_set_tool_disabled_by_id(3, true)  # Bucket
		_set_tool_disabled_by_id(4, true)  # Insert Image
		color_picker_button.color = active_layer.mask_color
	else:
		_set_tool_disabled_by_id(2, false)  # Smudge
		_set_tool_disabled_by_id(3, false)  # Bucket
		_set_tool_disabled_by_id(4, false)  # Insert Image
		color_picker_button.color = last_selected_color


func _on_active_layer_control_layer(is_control: bool) -> void:
	var was_control = is_active_layer_control  # Track previous state
	is_active_layer_control = is_control

	if is_control:
		# Check if it's a POSE control layer and auto-select pose tool
		if active_layer and active_layer.control_type == GfxLayerV2.ControlType.POSE:
			_select_tool_by_id(9)  # Pose Editor
		# Disable drawing tools that don't apply to control layers
		_set_tool_disabled_by_id(0, true)  # Brush
		_set_tool_disabled_by_id(1, true)  # Eraser
		_set_tool_disabled_by_id(2, true)  # Smudge
		_set_tool_disabled_by_id(3, true)  # Bucket
		_set_tool_disabled_by_id(4, true)  # Insert Image
	else:
		# Re-enable tools when switching away from control layer
		_set_tool_disabled_by_id(0, false)  # Brush
		_set_tool_disabled_by_id(1, false)  # Eraser
		_set_tool_disabled_by_id(2, false)  # Smudge
		_set_tool_disabled_by_id(3, false)  # Bucket
		_set_tool_disabled_by_id(4, false)  # Insert Image
		# Only switch back to Select tool if we were previously on a control layer
		if was_control:
			_select_tool_by_id(13)  # Select tool


func _on_image_gen_window_close_requested() -> void:
	image_gen_window.hide()
	response_layout_toggle()


func _on_color_picker_button_color_changed(color: Color) -> void:
	last_selected_color = color


func _on_layer_cards_popup_panel_close_requested() -> void:
	layer_cards_popup_panel.hide()
	response_layout_toggle()
	_reset_edit_ui_buttons()


func _on_back_button_pressed() -> void:
	image_gen_window.show()
	layer_cards_popup_panel.hide()
	_reset_edit_ui_buttons()


func _on_send_action_button_pressed() -> void:
	_on_edit_img_button_pressed()


func _on_resized() -> void:
	if is_node_ready():
		response_layout_toggle()

var floating_windows_active: = true  # Always use floating windows mode
func response_layout_toggle() -> void:
	# Always use popup/floating window mode for Layers and AI panels
	# Buttons are always visible, clicking them opens popup windows
	if full_size_ai_container.get_child_count() > 0:
		full_size_ai_container.remove_child(image_gen_panel_container)
		image_gen_window.size = image_gen_panel_container.size
		image_gen_window.add_child(image_gen_panel_container)
		image_gen_panel_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	prompt_button.show()

	if full_size_layers_container.get_child_count() > 0:
		full_size_layers_container.remove_child(layer_cards_panel_container)
		layer_cards_popup_panel.size = layer_cards_panel_container.size
		layer_cards_popup_panel.add_child(layer_cards_panel_container)
		layer_cards_panel_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer_cards_toggle_button.show()

	dock_panel_container.hide()


var draw_render_view: = false
func _on_workflow_option_button_item_selected(index: int) -> void:
	match index:
		0:  # Z-Turbo
			current_workflow = Workflow.Z_TURBO
			steps_spin_box.value = WORKFLOW_DEFAULT_STEPS[Workflow.Z_TURBO]
			cfg_spin_box.value = 1.0
			denoise_spin_box.value = 1.0
			edit_img_button.disabled = true
			send_mask_edit_button.disabled = true
			%ImagesContainer.hide()
		1:  # Qwen
			current_workflow = Workflow.QWEN
			steps_spin_box.value = WORKFLOW_DEFAULT_STEPS[Workflow.QWEN]
			cfg_spin_box.value = 1.0
			denoise_spin_box.value = 1.0
			edit_img_button.disabled = false
			send_mask_edit_button.disabled = false
			%ImagesContainer.show() 
			%ImageContainer2.show() 
			%ImageContainer3.hide()
			%ImageContainer1.show()
		2:  # Qwen 2511 Flex
			%ImagesContainer.show() 
			%ImageContainer2.show() 
			%ImageContainer3.show()
			%ImageContainer1.show()
			current_workflow = Workflow.QWEN_2511_FLEX
			steps_spin_box.value = WORKFLOW_DEFAULT_STEPS[Workflow.QWEN_2511_FLEX]
			cfg_spin_box.value = 1.0
			denoise_spin_box.value = 0.85
			edit_img_button.disabled = false
			send_mask_edit_button.disabled = true  # Flex doesn't use mask_edit, uses compose instead
	for button: Button in get_tree().get_nodes_in_group("imagesButtons"):
		if is_ancestor_of(button):
			button.disabled = index == 0
	_reset_edit_ui_buttons()


func _on_center_view_button_pressed() -> void:
	center_view()


## Position the drawing area at the top-left of the viewport
func _position_view_top_left() -> void:
	var viewport_size = input_area_camera.get_viewport().size
	var zoom_factor = input_area_camera.zoom.x
	var padding = Vector2(20, 20)
	input_area_camera.offset = Vector2.ZERO
	input_area_camera.position = (Vector2(viewport_size) / 2.0) / zoom_factor - padding


func _on_zoom_out_button_pressed() -> void:
	_zoom(layers_container.position + (layers_container.size /2.0) , ZOOM_DECREMENT - 0.15)


func _on_zoom_in_button_pressed() -> void:
	_zoom(layers_container.position + (layers_container.size /2.0), ZOOM_INCREMENT + 0.15)


func center_view(layer: GfxLayerV2 = null) -> void:
	if layer == null and active_layer != null:
		layer = active_layer
	else:
		layer = layers_container.get_child(0)
	if input_area_camera != null and layer != null:
		input_area_camera.position = layer.get_global_rect().get_center()
		input_area_camera.offset = Vector2.ZERO


func deselect_layers() -> void:
	for c: GfxLayerCard in layer_cards_container.get_children():
		c.selected = false
	for c: GfxLayerCard in mask_layer_cards_container.get_children():
		c.selected = false


#region Selection UI

## Popup menu item IDs for selection operations
enum SelectionMenuId {
	SELECT_ALL = 0,
	DESELECT = 1,
	INVERT = 2,
	SEPARATOR = 3,
	DELETE_CONTENTS = 4,
	FILL_WITH_COLOR = 5,
}

## Setup the popup menu for the selection indicator button
func _setup_selection_popup_menu() -> void:
	var popup := selection_indicator_button.get_popup()
	popup.clear()
	popup.add_item("Select All          Ctrl+A", SelectionMenuId.SELECT_ALL)
	popup.add_item("Deselect            Ctrl+D", SelectionMenuId.DESELECT)
	popup.add_item("Invert Selection    Ctrl+Shift+I", SelectionMenuId.INVERT)
	popup.add_separator()
	popup.add_item("Delete Contents     Del", SelectionMenuId.DELETE_CONTENTS)
	popup.add_item("Fill with Color     Alt+Backspace", SelectionMenuId.FILL_WITH_COLOR)
	popup.id_pressed.connect(_on_selection_popup_id_pressed)

## Called when selection changes to update the indicator button visibility
func _on_selection_changed() -> void:
	selection_indicator_button.visible = has_selection()

## Called when the selection indicator button's popup is about to show
func _on_selection_indicator_about_to_popup() -> void:
	# Refresh popup menu state if needed
	pass

## Handle selection popup menu item selection
func _on_selection_popup_id_pressed(id: int) -> void:
	match id:
		SelectionMenuId.SELECT_ALL:
			select_all()
		SelectionMenuId.DESELECT:
			clear_selection()
		SelectionMenuId.INVERT:
			invert_selection()
		SelectionMenuId.DELETE_CONTENTS:
			delete_selection()
		SelectionMenuId.FILL_WITH_COLOR:
			# Use the color from the brush color picker
			fill_selection(color_picker_button.color)

## Button handler for Select All in SelectionOptions
func _on_select_all_button_pressed() -> void:
	select_all()

## Button handler for Deselect in SelectionOptions
func _on_deselect_button_pressed() -> void:
	clear_selection()

## Button handler for Invert in SelectionOptions
func _on_invert_button_pressed() -> void:
	invert_selection()

## Button handler for Delete Selection Contents in SelectionOptions
func _on_delete_selection_button_pressed() -> void:
	delete_selection()

## Color picker handler for Fill Selection in SelectionOptions
func _on_fill_selection_color_changed(color: Color) -> void:
	fill_selection(color)

#endregion

## Export region and exit the render view tool
## Called automatically when user draws a valid selection rectangle
func export_region_and_exit() -> void:
	# Ensure the render view rectangle exists and has a valid size
	var export_rect = render_view_control._rect
	if not export_rect.size.x > 0 or not export_rect.size.y > 0:
		display_message("Error", "Selection rectangle is empty or invalid.")
		_exit_render_view_tool()
		return

	# Clear the selection rectangle immediately for better UX
	_exit_render_view_tool()

	# Show file dialog and wait for result
	var selected_path = await _show_save_dialog()
	if selected_path.is_empty():
		return

	# Ensure .png extension
	if not selected_path.ends_with(".png"):
		selected_path += ".png"

	# Capture the image from the saved rect
	var image: Image = await compose_region_image(export_rect)
	if image.is_empty():
		display_message("Error", "Failed to capture region image.")
		return

	# Convert to RGBA8 if needed
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)

	var error = image.save_png(selected_path)
	if error != OK:
		push_error("Failed to save image: " + str(error))
		display_message("Error", "Failed to save image to: " + selected_path)


## Show save dialog and return selected path, or empty string if cancelled
func _show_save_dialog() -> String:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.add_filter("*.png", "PNG Image")
	fd.title = "Export Region as PNG"
	add_child(fd)

	var result: Array = []  # Use array to capture in closure (reference type)
	fd.file_selected.connect(func(path: String): result.append(path))
	fd.canceled.connect(func(): pass)

	fd.popup_centered(Vector2i(800, 600))

	# Wait for either signal to fire
	while result.is_empty() and fd.visible:
		await get_tree().process_frame

	fd.queue_free()
	return result[0] if result.size() > 0 else ""


## Clean up and exit the render view tool, returning to default tool
func _exit_render_view_tool() -> void:
	render_view_control._rect = Rect2()
	render_view_control.draw_render_view = false
	render_view_control.queue_redraw()
	active_tool = null
	_select_tool_by_id(13)  # Select tool


func compose_region_image(region: Rect2, show_dialog: = true) -> Image:
	if region.size.x <= 0 or region.size.y <= 0:
		push_error("Cannot compose image for an empty or invalid region: %s" % region)
		return Image.new()

	if _current_compose_thread != null:
		return Image.new()

	if show_dialog:
		progress_window.popup_centered()
		progress_window_label.text = "Composing region image..."
		progress_window_bar.value = 0

	_current_compose_thread = Thread.new()
	_current_compose_thread.start(_compose_image_thread_worker.bind(GfxGraphicsPicture.collect(layers), region, _compose_revision))
	var image: Image = await compose_finished
	saved = true
	return image


## Activate the export region tool (called from Editor.gd ExportAreaButton)
func get_editor_actions() -> Array[Control]:
	var button := Button.new()
	button.text = "Export Area"
	button.pressed.connect(activate_export_region_tool)
	return [button]


func activate_export_region_tool() -> void:
	active_tool = render_view_tool
	render_view_control.draw_render_view = true
	render_view_control._rect = Rect2()
	render_view_control.queue_redraw()

#region Gen AI Prompt History
func _on_prompt_history_button_pressed() -> void:
	var hist_window: = Window.new()
	var root_vbox_container: = VBoxContainer.new()
	var panel: = PanelContainer.new()
	var scroll_container: = ScrollContainer.new()
	var label: = Label.new()
	
	add_child(hist_window)
	
	hist_window.size = Vector2i(400, 300)
	hist_window.title = "Prompt History"
	
	hist_window.add_child(root_vbox_container)
	root_vbox_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_vbox_container.set_offsets_preset(Control.PRESET_FULL_RECT)
	root_vbox_container.add_theme_constant_override("separation", 0)
	
	var content_margin: = MarginContainer.new()
	root_vbox_container.add_child(content_margin)
	content_margin.set_h_size_flags(Control.SIZE_EXPAND_FILL)
	content_margin.set_v_size_flags(Control.SIZE_EXPAND_FILL)
	
	content_margin.add_child(panel)
	panel.set_h_size_flags(Control.SIZE_EXPAND_FILL)
	panel.set_v_size_flags(Control.SIZE_EXPAND_FILL)
	
	panel.add_child(scroll_container)
	scroll_container.set_h_size_flags(Control.SIZE_EXPAND_FILL)
	scroll_container.set_v_size_flags(Control.SIZE_EXPAND_FILL)
	
	scroll_container.add_theme_constant_override("h_scroll_separation", 0)
	scroll_container.add_theme_constant_override("v_scroll_separation", 0)
	
	scroll_container.add_child(label)
	label.set_h_size_flags(Control.SIZE_EXPAND_FILL)
	label.set_v_size_flags(Control.SIZE_SHRINK_BEGIN)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	label.text = get_gen_ai_history()

	label.add_theme_color_override("font_color", Color.WHITE)

	hist_window.close_requested.connect(func() -> void:
		hist_window.queue_free()
	)
	
	hist_window.popup_centered()


func get_gen_ai_history() -> String:
	var file := FileAccess.open(HISTORY_PATH, FileAccess.READ)

	if file:
		var content = file.get_as_text()
		file.close()
		if content.is_empty():
			return "No History Found"
		return content
	else:
		return "No History Found"


func _csv_escape(text: String) -> String:
	var needs_quoting = text.contains(",") or text.contains("\"") or text.contains("\n")
	var escaped_text = text.replace("\"", "\"\"")
	
	if needs_quoting:
		return "\"" + escaped_text + "\""
	else:
		return escaped_text


func save_prompt_to_history(positive_prompt: String, negative_prompt: String) -> void:
	var file_path := HISTORY_PATH

	var current_time: = Time.get_datetime_string_from_system(true, true)

	var escaped_time: = _csv_escape(current_time)
	var escaped_positive_prompt: = _csv_escape(positive_prompt.strip_edges())
	var escaped_negative_prompt: = _csv_escape(negative_prompt.strip_edges())

	var history_entry: = "%s,%s,%s\n" % [escaped_time, escaped_positive_prompt, escaped_negative_prompt]

	# Check if file exists to determine if we need to write headers
	var file_exists: = FileAccess.file_exists(file_path)

	# Use WRITE mode if file doesn't exist, READ_WRITE if it does
	var file: FileAccess
	if file_exists:
		file = FileAccess.open(file_path, FileAccess.READ_WRITE)
	else:
		file = FileAccess.open(file_path, FileAccess.WRITE)

	if file:
		if not file_exists or file.get_length() == 0:
			file.store_string(_csv_escape("Timestamp") + "," + _csv_escape("Positive Prompt") + "," + _csv_escape("Negative Prompt") + "\n")

		file.seek_end()
		file.store_string(history_entry)
		file.close()
	else:
		push_error("Failed to open prompt history file for writing: %s" % file_path)

#endregion Gen AI Prompt History


@onready var main_h_split_container: HSplitContainer = %MainHSplitContainer
@onready var v: VBoxContainer = %v

func _on_main_h_split_container_dragged(_offset: int) -> void:
	# Dock panel dragging is disabled - always using floating windows mode
	pass

var dragging_split: = false
func _on_main_h_split_container_drag_ended() -> void:
	dragging_split = false


func _on_main_h_split_container_drag_started() -> void:
	dragging_split = true



func _on_update_button_pressed() -> void:
	_on_open_pose_editor_button_pressed()

var d_pose_controlller_enabled: = false
var is_d_pose_first_time: = true
func _on_d_pose_controller_button_toggled(toggled_on: bool) -> void:
	%"3DPoseViewportContainer".visible = toggled_on
	workflow_option_button.select(1)
	#_on_workflow_option_button_item_selected(1)  # Update current_workflow to Qwen when pose is enabled
	#workflow_option_button.disabled = toggled_on
	d_pose_controlller_enabled = toggled_on
	if is_d_pose_first_time:
		is_d_pose_first_time = false
		_on_open_pose_editor_button_pressed()
	_reset_edit_ui_buttons()
	if !toggled_on and pose_editor_window:
		pose_editor_window.hide()
	
	if !toggled_on:
		_reset_edit_ui_buttons()


func _on_three_image_workflow_button_pressed() -> void:
	# 3-Image Compose: Qwen 2511 Flex, images from Image 1, Image 2, Image 3 texture rects (same as Qwen edit flow)
	if current_workflow != Workflow.QWEN_2511_FLEX:
		display_message("Workflow", "3-image composition requires Qwen 2511 Flex workflow. Select it from the workflow dropdown.")
		return
	
	three_image_workflow_button.modulate = Color.LIME_GREEN
	send_prompt_button.disabled = true
	edit_img_button.disabled = true
	send_mask_edit_button.disabled = true
	
	if floating_windows_active:
		if !layer_cards_popup_panel.visible:
			layer_cards_popup_panel.position = Vector2(
				(
					image_gen_window.position.x 
					- layer_cards_popup_panel.size.x / 2.0
					+ image_gen_window.size.x / 2.0
				),
				image_gen_window.position.y + image_gen_window.size.y + 30
			)
			if layer_cards_popup_panel.get_child_count() > 0:
				layer_cards_popup_panel.show()
				layer_cards_popup_panel.borderless = false
				ai_action_label.text = "Fill Image 1, Image 2, and Image 3 slots above, then click Send to compose."
				%TopOfLayersContainer.show()
				send_action_button.disabled = false
				send_action_button.show()
			ai_request_type = AI_REQUEST.THREE_IMAGE_COMPOSE
		else:
			layer_cards_popup_panel.hide()
			layer_cards_popup_panel.borderless = true
			%TopOfLayersContainer.hide()
			send_action_button.disabled = true
			send_action_button.hide()
			
			three_image_workflow_button.modulate = Color.WHITE
			three_image_workflow_button.disabled = false
			send_prompt_button.disabled = false
			send_mask_edit_button.disabled = false
			edit_img_button.disabled = false
	else:
		ai_request_type = AI_REQUEST.THREE_IMAGE_COMPOSE
		send_action_button.pressed.emit()


func _on_load_image_1_button_pressed() -> void:
	image_file_dialog("image1_texture")


func _on_load_image_2_button_pressed() -> void:
	image_file_dialog("image2_texture")


func _on_load_image_3_button_pressed() -> void:
	image_file_dialog("image3_texture")


func _on_pose_editor_image_1_button_pressed() -> void:
	add_image_destination = "image1_texture"
	_on_open_pose_editor_button_pressed()


func _on_pose_editor_image_2_button_pressed() -> void:
	add_image_destination = "image2_texture"
	_on_open_pose_editor_button_pressed()


func _on_pose_editor_image_3_button_pressed() -> void:
	add_image_destination = "image3_texture"
	_on_open_pose_editor_button_pressed()


func _on_pick_image_1_button_pressed() -> void:
	add_image_destination = "image1_texture"
	_show_layer_cards_popup_below_toggle()


func _on_pick_image_2_button_pressed() -> void:
	add_image_destination = "image2_texture"
	_show_layer_cards_popup_below_toggle()


func _on_pick_image_3_button_pressed() -> void:
	add_image_destination = "image3_texture"
	_show_layer_cards_popup_below_toggle()

static var placeholder_image_text = preload("assets/placeholder_image.tres")
func _on_clear_image_2_button_pressed() -> void:
	image2_image = null
	image2_layer_type = GfxLayerV2.Type.IMAGE
	image2_mask_color_name = "red"
	image_2_texture_rect.texture = placeholder_image_text


func _on_clear_image_3_button_pressed() -> void:
	image3_image = null
	image3_layer_type = GfxLayerV2.Type.IMAGE
	image_3_texture_rect.texture = placeholder_image_text


func _on_clear_image_1_button_pressed() -> void:
	image1_image = null
	image1_layer_type = GfxLayerV2.Type.IMAGE
	image_1_texture_rect.texture = placeholder_image_text
