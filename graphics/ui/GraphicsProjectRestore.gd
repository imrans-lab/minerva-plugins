extends RefCounted
const GfxCloudControl = preload("CloudControl.gd")
const GfxGraphicsEditorV2 = preload("GraphicsEditorV2.gd")
const GfxLayerV2 = preload("LayerV2.gd")
const LEGACY_ENUM_FIELDS := {
	GfxLayerV2.Type.SPEECH_BUBBLE: {"speech_bubble_type": GfxCloudControl.Type},
	GfxLayerV2.Type.DIAGRAM_SHAPE: {"diagram_shape_type": GfxLayerV2.DiagramShapeType},
	GfxLayerV2.Type.DIAGRAM_CONNECTOR: {
		"connector_source_anchor": GfxLayerV2.AnchorPoint,
		"connector_target_anchor": GfxLayerV2.AnchorPoint,
		"connector_arrow_head": GfxLayerV2.ArrowHeadType,
		"connector_routing": GfxLayerV2.ConnectorRouting,
	},
}


## Reads both unversioned formats using the built-in editor's per-record rules.
static func read_legacy(saved_content: Variant) -> Dictionary:
	var content: Dictionary
	if saved_content is Dictionary:
		for key: String in ["version", "canvas_size", "selected_layers", "preview_png", "retained_legacy_source"]:
			if saved_content.has(key):
				return {}
		content = saved_content
	elif saved_content is Array:
		content = {"layers": saved_content}

	var saved_layers: Variant = content.get("layers")
	if not saved_layers is Array:
		return {}

	var records: Array[Dictionary] = []
	var skipped: int = 0
	var damaged: bool = false
	var dimensions := Vector2i(1000, 1000)
	var axes: Array[String] = ["canvas_size_x", "canvas_size_y"]
	for axis: int in range(axes.size()):
		var key := axes[axis]
		if content.has(key):
			var value := _number(content, key, NAN)
			if is_finite(value) and value >= 1.0 and value < 2147483648.0:
				dimensions[axis] = int(value)
			else:
				damaged = true

	for entry: Variant in saved_layers:
		if not entry is Dictionary:
			skipped += 1
			continue
		var record: Dictionary = entry.duplicate()
		var default_type: float = NAN if record.has("type") else float(GfxLayerV2.Type.DRAWING)
		var raw_type := _number(record, "type", default_type)
		if not is_finite(raw_type) or raw_type != floorf(raw_type) or int(raw_type) not in GfxLayerV2.Type.values():
			skipped += 1
			continue
		var layer_type := int(raw_type) as GfxLayerV2.Type
		var enum_fields: Dictionary = LEGACY_ENUM_FIELDS.get(layer_type, {})
		for field: String in enum_fields:
			if record.has(field):
				var value := _number(record, field, NAN)
				if not is_finite(value) or int(value) not in enum_fields[field].values():
					record.erase(field)
					damaged = true
		var image := read_png(record.get("layer_img"))
		if image == null and requires_raster(layer_type):
			skipped += 1
			continue
		var original := read_png(record.get("base_img"))
		if (image == null and record.has("layer_img")) or (original == null and record.has("base_img")):
			damaged = true
		records.append({"record": record, "type": layer_type, "image": image, "base": original})

	if records.is_empty() and skipped > 0:
		return {}
	return {"content": content, "canvas_size": dimensions, "records": records, "skipped": skipped, "damaged": damaged}


static func apply_legacy(graphics: GfxGraphicsEditorV2, decoded: Dictionary) -> void:
	var content: Dictionary = decoded["content"]
	graphics.canvas_size = decoded["canvas_size"]
	var saved_selection: Variant = content.get("selected_layer_names", [])
	var selected_names: Array = saved_selection if saved_selection is Array else []
	var by_name: Dictionary[String, GfxLayerV2] = {}
	var connector_records: Dictionary[GfxLayerV2, Dictionary] = {}
	for entry: Dictionary in decoded["records"]:
		var record: Dictionary = entry["record"]
		var layer_name := str(record.get("name", "Layer"))
		var layer_type: GfxLayerV2.Type = entry["type"]
		var layer := _create_layer(record, layer_name, layer_type)
		layer.locked = _flag(record, "locked", false)
		attach_layer(graphics, layer, selected_names.has(layer_name))
		layer.layer_title = str(layer.name)

		_apply_geometry(layer, record, entry["image"])
		layer.restore_project_image(entry["image"], entry["base"])
		by_name[layer_name] = layer
		if layer.type == GfxLayerV2.Type.DIAGRAM_CONNECTOR:
			connector_records[layer] = record

	for layer: GfxLayerV2 in connector_records:
		var record: Dictionary = connector_records[layer]
		var source: GfxLayerV2 = by_name.get(str(record.get("connector_source_layer_name", "")))
		var target: GfxLayerV2 = by_name.get(str(record.get("connector_target_layer_name", "")))
		layer.connect_shape_layers(source, target)
		if source == null or target == null:
			graphics.notify("A saved diagram connector could not find both layers.", "warning")


static func attach_layer(graphics: GfxGraphicsEditorV2, layer: GfxLayerV2, selected: bool) -> void:
	match layer.type:
		GfxLayerV2.Type.MASK:
			graphics.add_mask_layer(layer, selected)
		GfxLayerV2.Type.CONTROL:
			graphics.add_control_layer(layer, selected)
		_:
			graphics.add_layer(layer, selected)


static func requires_raster(layer_type: GfxLayerV2.Type) -> bool:
	return layer_type in [GfxLayerV2.Type.IMAGE, GfxLayerV2.Type.DRAWING, GfxLayerV2.Type.MASK, GfxLayerV2.Type.CONTROL]


static func _create_layer(record: Dictionary, layer_name: String, layer_type: GfxLayerV2.Type) -> GfxLayerV2:
	match layer_type:
		GfxLayerV2.Type.SPEECH_BUBBLE:
			return GfxLayerV2.create_speech_bubble_layer(layer_name, int(_number(record, "speech_bubble_type", GfxCloudControl.Type.ELLIPSE)) as GfxCloudControl.Type)
		GfxLayerV2.Type.TEXT:
			return GfxLayerV2.create_text_layer(layer_name, "", ThemeDB.get_fallback_font(), 48, Color.BLACK, Color.BLACK, 2)
		GfxLayerV2.Type.DIAGRAM_SHAPE:
			return _create_shape(record, layer_name)
		GfxLayerV2.Type.DIAGRAM_CONNECTOR:
			return _create_connector(record, layer_name)
		_:
			return GfxLayerV2.create_raster_layer(layer_name, layer_type)


static func _create_shape(record: Dictionary, layer_name: String) -> GfxLayerV2:
	var size := Vector2(_number(record, "size_x", 100), _number(record, "size_y", 100))
	var layer := GfxLayerV2.create_diagram_shape(
		layer_name,
		int(_number(record, "diagram_shape_type", GfxLayerV2.DiagramShapeType.RECTANGLE)) as GfxLayerV2.DiagramShapeType,
		size,
		_read_color(record, "diagram_stroke_color", Color.BLACK),
		_read_color(record, "diagram_fill_color", Color(0.0, 0.0, 0.0, 0.0)),
		int(_number(record, "diagram_stroke_width", 2))
	)
	layer.diagram_text_content = str(record.get("diagram_text_content", ""))
	layer.diagram_text_font_size = int(_number(record, "diagram_text_font_size", 14))
	layer.diagram_text_color = _read_color(record, "diagram_text_color", Color.BLACK)
	layer.diagram_text_bold = _flag(record, "diagram_text_bold", false)
	layer.diagram_text_italic = _flag(record, "diagram_text_italic", false)
	layer.diagram_text_underline = _flag(record, "diagram_text_underline", false)
	layer.diagram_text_strikethrough = _flag(record, "diagram_text_strikethrough", false)
	return layer


static func _create_connector(record: Dictionary, layer_name: String) -> GfxLayerV2:
	var layer := GfxLayerV2.create_connector_layer(layer_name)
	layer.connector_source_anchor = int(_number(record, "connector_source_anchor", GfxLayerV2.AnchorPoint.RIGHT)) as GfxLayerV2.AnchorPoint
	layer.connector_target_anchor = int(_number(record, "connector_target_anchor", GfxLayerV2.AnchorPoint.LEFT)) as GfxLayerV2.AnchorPoint
	layer.connector_line_color = _read_color(record, "connector_line_color", layer.connector_line_color)
	layer.connector_line_width = int(_number(record, "connector_line_width", 2))
	layer.connector_arrow_head = int(_number(record, "connector_arrow_head", GfxLayerV2.ArrowHeadType.SINGLE)) as GfxLayerV2.ArrowHeadType
	layer.connector_routing = int(_number(record, "connector_routing", GfxLayerV2.ConnectorRouting.ORTHOGONAL)) as GfxLayerV2.ConnectorRouting
	var saved_waypoints: Variant = record.get("connector_manual_waypoints", [])
	if saved_waypoints is Array:
		for waypoint: Variant in saved_waypoints:
			if waypoint is Dictionary:
				var point: Dictionary = waypoint
				layer.connector_manual_waypoints.append(Vector2(_number(point, "x", 0), _number(point, "y", 0)))
	layer.connector_text_content = str(record.get("connector_text_content", ""))
	layer.connector_text_font_size = int(_number(record, "connector_text_font_size", 12))
	layer.connector_text_color = _read_color(record, "connector_text_color", Color.BLACK)
	return layer


static func _apply_geometry(layer: GfxLayerV2, record: Dictionary, image: Image) -> void:
	var default_size: Vector2 = Vector2(image.get_size()) if image != null else layer.size
	layer.position = Vector2(_number(record, "position_x", 0), _number(record, "position_y", 0))
	layer.size = Vector2(_number(record, "size_x", default_size.x), _number(record, "size_y", default_size.y))
	layer.rotation = _number(record, "rotation", 0)
	layer.pivot_offset = Vector2(
		_number(record, "pivot_offset_x", layer.size.x / 2),
		_number(record, "pivot_offset_y", layer.size.y / 2)
	)
	layer.visible = _flag(record, "visible", true)
	layer.outline_visible = _flag(record, "outline_visible", false)
	layer.outline_color = _read_color(record, "outline_color", Color(1.0, 0.5, 0.0, 1.0))
	if layer.speech_bubble != null:
		layer.speech_bubble.size = layer.size
	layer.queue_redraw()


static func read_png(encoded: Variant) -> Image:
	if not encoded is String:
		return null
	var pixels: String = encoded
	if not pixels.begins_with("iVBORw0KGgo"):
		return null
	var buffer := Marshalls.base64_to_raw(pixels)
	if buffer.is_empty():
		return null
	var image := Image.new()
	return image if image.load_png_from_buffer(buffer) == OK and not image.is_empty() else null


static func _number(record: Dictionary, key: String, fallback: float) -> float:
	var value: Variant = record.get(key)
	if value is int:
		var integer: int = value
		return float(integer)
	if value is float:
		var number: float = value
		if is_finite(number):
			return number
	return fallback


static func _flag(record: Dictionary, key: String, fallback: bool) -> bool:
	var value: Variant = record.get(key)
	if value is bool:
		var flag: bool = value
		return flag
	return fallback


static func _read_color(record: Dictionary, key: String, fallback: Color) -> Color:
	return Color(
		_number(record, key + "_r", fallback.r),
		_number(record, key + "_g", fallback.g),
		_number(record, key + "_b", fallback.b),
		_number(record, key + "_a", fallback.a)
	)
