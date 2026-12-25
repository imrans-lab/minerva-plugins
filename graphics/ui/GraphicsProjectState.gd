extends RefCounted

const GfxCloudControl = preload("CloudControl.gd")
const GfxGraphicsEditorV2 = preload("GraphicsEditorV2.gd")
const GfxLayerCard = preload("LayerCard.gd")
const GfxLayerV2 = preload("LayerV2.gd")
const GfxProjectRestore = preload("GraphicsProjectRestore.gd")
const GfxTextTool = preload("tools/TextTool.gd")

const VERSION := 2

const COMMON_PROPERTIES := {
	"layer_title": TYPE_STRING, "position": TYPE_VECTOR2, "size": TYPE_VECTOR2,
	"rotation": TYPE_FLOAT, "pivot_offset": TYPE_VECTOR2, "scale": TYPE_VECTOR2,
	"modulate": TYPE_COLOR, "self_modulate": TYPE_COLOR, "visible": TYPE_BOOL,
	"locked": TYPE_BOOL, "outline_visible": TYPE_BOOL, "outline_color": TYPE_COLOR,
	"linked_note_uuid": TYPE_STRING,
}
const TYPE_PROPERTIES := {
	GfxLayerV2.Type.MASK: {"mask_color": TYPE_COLOR, "mask_color_name": TYPE_STRING, "lock_color": TYPE_BOOL},
	GfxLayerV2.Type.CONTROL: {"control_type": GfxLayerV2.ControlType, "control_strength": TYPE_FLOAT},
	GfxLayerV2.Type.TEXT: {
		"text_content": TYPE_STRING, "text_font": TYPE_OBJECT, "text_font_size": TYPE_INT,
		"text_fill_color": TYPE_COLOR, "text_stroke_color": TYPE_COLOR, "text_stroke_width": TYPE_INT,
	},
	GfxLayerV2.Type.DIAGRAM_SHAPE: {
		"diagram_shape_type": GfxLayerV2.DiagramShapeType, "diagram_stroke_color": TYPE_COLOR,
		"diagram_stroke_width": TYPE_INT, "diagram_fill_color": TYPE_COLOR, "diagram_text_content": TYPE_STRING,
		"diagram_text_font": TYPE_OBJECT, "diagram_text_font_size": TYPE_INT, "diagram_text_color": TYPE_COLOR,
		"diagram_text_bold": TYPE_BOOL, "diagram_text_italic": TYPE_BOOL, "diagram_text_underline": TYPE_BOOL,
		"diagram_text_strikethrough": TYPE_BOOL,
	},
	GfxLayerV2.Type.DIAGRAM_CONNECTOR: {
		"connector_source_anchor": GfxLayerV2.AnchorPoint, "connector_target_anchor": GfxLayerV2.AnchorPoint,
		"connector_line_color": TYPE_COLOR, "connector_line_width": TYPE_INT,
		"connector_arrow_head": GfxLayerV2.ArrowHeadType, "connector_routing": GfxLayerV2.ConnectorRouting,
		"connector_manual_waypoints": TYPE_PACKED_VECTOR2_ARRAY, "connector_text_content": TYPE_STRING,
		"connector_text_font": TYPE_OBJECT, "connector_text_font_size": TYPE_INT, "connector_text_color": TYPE_COLOR,
	},
}
const BUBBLE_PROPERTIES := {
	"type": GfxCloudControl.Type, "text": TYPE_STRING, "font": TYPE_OBJECT, "font_size": TYPE_INT,
	"position": TYPE_VECTOR2, "size": TYPE_VECTOR2, "scale": TYPE_VECTOR2, "pivot_offset": TYPE_VECTOR2,
	"rotation": TYPE_FLOAT, "modulate": TYPE_COLOR, "self_modulate": TYPE_COLOR,
}


static func capture(graphics: GfxGraphicsEditorV2, preview: Image, legacy_source: Variant) -> Dictionary:
	var layers: Array[GfxLayerV2] = []
	for layer: GfxLayerV2 in graphics.layers:
		if not layer.is_queued_for_deletion():
			layers.append(layer)

	var records: Array[Dictionary] = []
	var selection: Array[int] = []
	for index: int in range(layers.size()):
		var layer := layers[index]
		var record := {
			"type": layer.type,
			"properties": _encode_properties(layer, _schema(layer.type)),
		}
		if layer.image != null and not layer.image.is_empty():
			record["layer_img"] = _png(layer.image)
		if layer.base_image != null and not layer.base_image.is_empty():
			record["base_img"] = _png(layer.base_image)
		if layer.type == GfxLayerV2.Type.DIAGRAM_CONNECTOR:
			record["source"] = _reference_index(layers, layer._source_layer_ref)
			record["target"] = _reference_index(layers, layer._target_layer_ref)
		var mask: Variant = layer.get_meta("linked_mask_layer", null) if layer.has_meta("linked_mask_layer") else null
		if is_instance_valid(mask):
			var mask_index := layers.find(mask)
			if mask_index >= 0:
				record["linked_mask"] = mask_index
		if layer.speech_bubble != null:
			record["bubble"] = _encode_bubble(layer.speech_bubble)
		records.append(record)
		var card := layer.get_meta("layer_card") as GfxLayerCard
		if card.selected:
			selection.append(index)
	var state := {
		"version": VERSION,
		"canvas_size": [graphics.canvas_size.x, graphics.canvas_size.y],
		"layers": records,
		"selected_layers": selection,
		"preview_png": "" if preview.is_empty() else _png(preview),
	}
	if legacy_source != null:
		state["retained_legacy_source"] = legacy_source
	return state


static func restore(graphics: GfxGraphicsEditorV2, state: Dictionary) -> bool:
	var decoded := _decode(state)
	if decoded.is_empty():
		return false

	graphics.begin_document_replacement()
	graphics.canvas_size = decoded["canvas_size"]
	var selection: Array = decoded["selected_layers"]
	var layers: Array[GfxLayerV2] = []
	var records: Array = decoded["layers"]
	for index: int in range(records.size()):
		var record: Dictionary = records[index]
		var layer_type: GfxLayerV2.Type = record["type"]
		var properties: Dictionary = record["properties"]
		var title: String = properties["layer_title"]
		var layer: GfxLayerV2
		if layer_type == GfxLayerV2.Type.SPEECH_BUBBLE:
			layer = GfxLayerV2.create_speech_bubble_layer(title, record["bubble"]["properties"]["type"])
		elif layer_type == GfxLayerV2.Type.DIAGRAM_SHAPE:
			layer = GfxLayerV2.create_diagram_shape(title, properties["diagram_shape_type"], properties["size"])
		else:
			layer = GfxLayerV2.create_raster_layer(title, layer_type)

		layer.locked = properties["locked"]
		GfxProjectRestore.attach_layer(graphics, layer, selection.has(index))
		_apply_properties(layer, properties)
		layer.restore_project_image(record["image"], record["base_image"])
		if layer.speech_bubble != null:
			_apply_bubble(layer.speech_bubble, record["bubble"])
		layer.force_update_transform()
		layers.append(layer)

	for index: int in range(layers.size()):
		var layer := layers[index]
		var record: Dictionary = records[index]
		if layer.type == GfxLayerV2.Type.DIAGRAM_CONNECTOR:
			layer.connect_shape_layers(_endpoint(layers, record["source"]), _endpoint(layers, record["target"]))
		if record.has("linked_mask"):
			var card := layer.get_meta("layer_card") as GfxLayerCard
			var mask_layer := layers[int(record["linked_mask"])]
			card.link_mask(mask_layer.get_meta("layer_card") as GfxLayerCard)
	graphics.retain_legacy_source(state.get("retained_legacy_source"))
	graphics.finish_document_replacement()
	return true


static func _decode(state: Dictionary) -> Dictionary:
	var size: Variant = _decode_value(state.get("canvas_size"), TYPE_VECTOR2)
	var layers: Variant = state.get("layers")
	var selection: Variant = state.get("selected_layers")
	var preview: Variant = state.get("preview_png")
	var legacy: Variant = state.get("retained_legacy_source")
	if size == null or not _integer(size.x) or not _integer(size.y) or size.x <= 0 or size.y <= 0:
		return {}
	if not layers is Array or not selection is Array or not preview is String:
		return {}
	if not preview.is_empty() and GfxProjectRestore.read_png(preview) == null:
		return {}
	if state.has("retained_legacy_source") and not (legacy is Dictionary or legacy is Array):
		return {}
	var selected_indices: Array[int] = []
	for index: Variant in selection:
		if not _integer(index) or index < 0 or index >= layers.size() or selected_indices.has(int(index)):
			return {}
		selected_indices.append(int(index))

	var decoded: Array[Dictionary] = []
	for raw: Variant in layers:
		if not raw is Dictionary:
			return {}
		var record := _decode_layer(raw)
		if record.is_empty():
			return {}
		decoded.append(record)

	for record: Dictionary in decoded:
		if record["type"] == GfxLayerV2.Type.DIAGRAM_CONNECTOR:
			for key: String in ["source", "target"]:
				var endpoint: Variant = record.get(key)
				if not _integer(endpoint) or endpoint < -1 or endpoint >= decoded.size():
					return {}
				if endpoint >= 0 and decoded[int(endpoint)]["type"] != GfxLayerV2.Type.DIAGRAM_SHAPE:
					return {}
		if record.has("linked_mask"):
			var index: Variant = record["linked_mask"]
			if not _integer(index) or index < 0 or index >= decoded.size() or decoded[int(index)]["type"] != GfxLayerV2.Type.MASK:
				return {}
	return {"canvas_size": Vector2i(size), "selected_layers": selected_indices, "layers": decoded}


static func _decode_layer(record: Dictionary) -> Dictionary:
	var raw_type: Variant = record.get("type")
	if not _integer(raw_type) or int(raw_type) not in GfxLayerV2.Type.values():
		return {}
	var layer_type := int(raw_type) as GfxLayerV2.Type
	var properties := _decode_properties(record.get("properties"), _schema(layer_type))
	if properties.is_empty() or properties["size"].x < 0 or properties["size"].y < 0:
		return {}
	var image := GfxProjectRestore.read_png(record.get("layer_img"))
	var base_image := GfxProjectRestore.read_png(record.get("base_img"))
	if image == null and record.has("layer_img"):
		return {}
	if base_image == null and record.has("base_img"):
		return {}
	var decoded := {
		"type": layer_type, "properties": properties, "image": image, "base_image": base_image,
	}
	if layer_type == GfxLayerV2.Type.DIAGRAM_CONNECTOR:
		decoded["source"] = record.get("source")
		decoded["target"] = record.get("target")
	if record.has("linked_mask"):
		decoded["linked_mask"] = record["linked_mask"]
	if layer_type == GfxLayerV2.Type.SPEECH_BUBBLE:
		var bubble := _decode_bubble(record.get("bubble"))
		if bubble.is_empty():
			return {}
		decoded["bubble"] = bubble
	return decoded


static func _schema(layer_type: GfxLayerV2.Type) -> Dictionary:
	return COMMON_PROPERTIES.merged(TYPE_PROPERTIES.get(layer_type, {}))


static func _encode_properties(object: Object, schema: Dictionary) -> Dictionary:
	var result := {}
	for key: String in schema:
		result[key] = _encode_value(object.get(key))
	return result


static func _decode_properties(raw: Variant, schema: Dictionary) -> Dictionary:
	if not raw is Dictionary or raw.size() != schema.size():
		return {}
	var result := {}
	for key: String in schema:
		var value: Variant = _decode_value(raw.get(key), schema[key])
		if value == null:
			return {}
		result[key] = value
	return result


static func _apply_properties(object: Object, properties: Dictionary) -> void:
	for key: String in properties:
		object.set(key, properties[key])


static func _encode_value(value: Variant) -> Variant:
	match typeof(value):
		TYPE_VECTOR2:
			return [value.x, value.y]
		TYPE_COLOR:
			return [value.r, value.g, value.b, value.a]
		TYPE_PACKED_VECTOR2_ARRAY:
			var points: Array[Array] = []
			for point: Vector2 in value:
				points.append([point.x, point.y])
			return points
		TYPE_OBJECT:
			return value.resource_path if value is Font and value.resource_path in GfxTextTool.FONTS else ""
		TYPE_NIL:
			return ""
		_:
			return value


static func _decode_value(value: Variant, kind: Variant) -> Variant:
	if kind is Dictionary:
		return int(value) if _integer(value) and int(value) in kind.values() else null
	match kind:
		TYPE_BOOL, TYPE_STRING:
			return value if typeof(value) == kind else null
		TYPE_FLOAT:
			return float(value) if _finite_number(value) else null
		TYPE_INT:
			return int(value) if _integer(value) else null
		TYPE_VECTOR2:
			return Vector2(value[0], value[1]) if _numeric_array(value, 2) else null
		TYPE_COLOR:
			return Color(value[0], value[1], value[2], value[3]) if _numeric_array(value, 4) else null
		TYPE_OBJECT:
			if value == "":
				return ThemeDB.get_fallback_font()
			return load(value) as Font if value is String and value in GfxTextTool.FONTS else null
		TYPE_PACKED_VECTOR2_ARRAY:
			if not value is Array:
				return null
			var points := PackedVector2Array()
			for point: Variant in value:
				if not _numeric_array(point, 2):
					return null
				points.append(Vector2(point[0], point[1]))
			return points
	return null


static func _numeric_array(value: Variant, count: int) -> bool:
	if not value is Array or value.size() != count:
		return false
	for component: Variant in value:
		if not _finite_number(component):
			return false
	return true


static func _finite_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and absf(float(value)) < 2147483648.0


static func _integer(value: Variant) -> bool:
	return _finite_number(value) and floorf(float(value)) == float(value)


static func _reference_index(layers: Array[GfxLayerV2], reference: WeakRef) -> int:
	var target: Variant = reference.get_ref() if reference != null else null
	return layers.find(target) if is_instance_valid(target) else -1


static func _endpoint(layers: Array[GfxLayerV2], index: int) -> GfxLayerV2:
	return layers[index] if index >= 0 else null


static func _png(image: Image) -> String:
	return Marshalls.raw_to_base64(image.save_png_to_buffer())


static func _encode_bubble(bubble: GfxCloudControl) -> Dictionary:
	var properties := _encode_properties(bubble, BUBBLE_PROPERTIES)
	properties["text"] = bubble._text_edit.text if bubble.editing else bubble.text
	var tail_points: Array[Array] = []
	for point: Variant in bubble.tail.points:
		tail_points.append([typeof(point), _encode_value(point)])
	var curve: Array[Array] = []
	for point in bubble._bezier_curve.points:
		curve.append([_encode_value(point.position), _encode_value(point.control_point_in), _encode_value(point.control_point_out)])
	return {
		"properties": properties,
		"upper": _encode_value(bubble._upper_resizer.position),
		"lower": _encode_value(bubble._lower_resizer.position),
		"tail": tail_points,
		"curve": curve,
	}


static func _decode_bubble(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var properties := _decode_properties(raw.get("properties"), BUBBLE_PROPERTIES)
	var upper: Variant = _decode_value(raw.get("upper"), TYPE_VECTOR2)
	var lower: Variant = _decode_value(raw.get("lower"), TYPE_VECTOR2)
	var tail: Variant = raw.get("tail")
	var curve: Variant = raw.get("curve")
	if properties.is_empty() or upper == null or lower == null or not tail is Array or not curve is Array:
		return {}
	var points: Array = []
	for entry: Variant in tail:
		if not entry is Array or entry.size() != 2 or not _integer(entry[0]) or int(entry[0]) not in [TYPE_VECTOR2, TYPE_INT, TYPE_FLOAT]:
			return {}
		var point: Variant = _decode_value(entry[1], int(entry[0]))
		if point == null:
			return {}
		points.append(point)
	var handles: Array[Array] = []
	for entry: Variant in curve:
		if not entry is Array or entry.size() != 3:
			return {}
		var vectors: Array[Vector2] = []
		for point: Variant in entry:
			if not _numeric_array(point, 2):
				return {}
			vectors.append(Vector2(point[0], point[1]))
		handles.append(vectors)
	return {"properties": properties, "upper": upper, "lower": lower, "tail": points, "curve": handles}


static func _apply_bubble(bubble: GfxCloudControl, record: Dictionary) -> void:
	_apply_properties(bubble, record["properties"])
	bubble.set_bounding_rect(Rect2(record["upper"], record["lower"] - record["upper"]))
	bubble._text_edit.text = bubble.text
	bubble.editing = false
	bubble.tail.points = record["tail"]
	for handles: Array in record["curve"]:
		bubble._bezier_curve.create_point(handles[0])
	for index: int in range(bubble._bezier_curve.points.size()):
		bubble._bezier_curve.points[index].control_point_in = record["curve"][index][1]
		bubble._bezier_curve.points[index].control_point_out = record["curve"][index][2]
