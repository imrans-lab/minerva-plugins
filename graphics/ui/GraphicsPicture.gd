extends RefCounted

const GfxLayerV2 = preload("LayerV2.gd")
const MAX_PICTURE_SIDE := 16384
const SIZE_ERROR := "The picture exceeds the Graphics rendering size limit."
const RENDER_ERROR := "A visible Graphics layer could not be drawn."


## Collects layer pixels on the main thread. Pure image composition can use a worker.
static func collect(layers: Array[GfxLayerV2], selection: Array[GfxLayerV2] = []) -> Dictionary:
	var data: Array[Dictionary] = []
	var detached: Array[Dictionary] = []
	var error := ""
	var limit := MAX_PICTURE_SIDE
	var device := RenderingServer.get_rendering_device()
	if device != null:
		limit = mini(limit, device.limit_get(RenderingDevice.LIMIT_MAX_TEXTURE_SIZE_2D))
	for layer: GfxLayerV2 in layers:
		if not layer.visible or layer.is_queued_for_deletion() or (not selection.is_empty() and not selection.has(layer)):
			continue
		if layer.type in [GfxLayerV2.Type.TEXT, GfxLayerV2.Type.DIAGRAM_SHAPE, GfxLayerV2.Type.DIAGRAM_CONNECTOR, GfxLayerV2.Type.SPEECH_BUBBLE]:
			var entry := _queue_layer(layer, limit)
			if entry.has("error"):
				error = entry["error"]
				break
			if not entry.is_empty():
				entry["stack"] = Vector2i(layer.z_index, layer.get_index())
				detached.append(entry)
				data.append(entry)
		elif layer.image != null and not layer.image.is_empty() and layer.size.x > 0 and layer.size.y > 0:
			var raster_transform := layer.get_transform().scaled_local(layer.size / Vector2(layer.image.get_size()))
			if raster_transform.determinant() != 0.0:
				var raster_area := raster_transform * Rect2(Vector2.ZERO, Vector2(layer.image.get_size()))
				if not _can_render_rect(raster_area, limit):
					error = SIZE_ERROR
					break
				data.append({
					"image": layer.image, "transform": raster_transform,
					"modulation": layer.modulate * layer.texture_rect.modulate * layer.texture_rect.self_modulate,
					"stack": Vector2i(
						layer.texture_rect.z_index + (layer.z_index if layer.texture_rect.z_as_relative else 0),
						layer.get_index()
					),
				})

	if not detached.is_empty():
		# The detached viewports have no windows or scene callbacks. Submit them together.
		RenderingServer.force_draw(false)
		for entry: Dictionary in detached:
			var viewport: RID = entry["viewport"]
			var image := RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(viewport))
			RenderingServer.free_rid(entry["item"])
			RenderingServer.free_rid(entry["canvas"])
			RenderingServer.free_rid(viewport)
			entry.erase("item")
			entry.erase("canvas")
			entry.erase("viewport")
			if image != null and not image.is_empty() and image.get_size() == entry["size"]:
				entry["image"] = _straight_alpha(image)
			else:
				error = RENDER_ERROR
	if not error.is_empty():
		return {"error": error}
	# Match the texture and drawing items' canvas order, including absolute texture z indices.
	data.sort_custom(_below)
	return {"layers": data, "limit": limit}


static func _below(first: Dictionary, second: Dictionary) -> bool:
	var lower: Vector2i = first["stack"]
	var upper: Vector2i = second["stack"]
	return lower.x < upper.x or (lower.x == upper.x and lower.y < upper.y)


static func _queue_layer(layer: GfxLayerV2, limit: int) -> Dictionary:
	var bounds := layer.picture_bounds()
	if not bounds.has_area():
		return {}
	var placement := layer.get_transform()
	var modulation := layer.modulate * layer.self_modulate
	if layer.speech_bubble != null:
		var bubble := layer.speech_bubble
		placement = placement * bubble.get_parent().get_transform() * bubble.get_transform()
		modulation = layer.modulate * bubble.modulate * bubble.self_modulate
	if placement.determinant() == 0.0:
		return {}
	var footprint := placement * bounds
	if not _can_render_rect(footprint, limit):
		return {"error": SIZE_ERROR}
	var area := _pixel_bounds(footprint)
	if not area.has_area():
		return {"error": RENDER_ERROR}
	var viewport := RenderingServer.viewport_create()
	var canvas := RenderingServer.canvas_create()
	var item := RenderingServer.canvas_item_create()
	RenderingServer.viewport_set_size(viewport, area.size.x, area.size.y)
	RenderingServer.viewport_set_transparent_background(viewport, true)
	RenderingServer.viewport_set_active(viewport, true)
	RenderingServer.viewport_attach_canvas(viewport, canvas)
	RenderingServer.canvas_item_set_parent(item, canvas)
	placement.origin -= Vector2(area.position)
	RenderingServer.canvas_item_set_transform(item, placement)
	RenderingServer.canvas_item_set_modulate(item, modulation)
	layer.paint_picture(item)
	RenderingServer.viewport_set_update_mode(viewport, RenderingServer.VIEWPORT_UPDATE_ONCE)
	return {
		"viewport": viewport, "canvas": canvas, "item": item, "size": area.size,
		"transform": Transform2D(0.0, Vector2(area.position)), "modulation": Color.WHITE,
	}


## Transparent offscreen targets contain premultiplied pixels. Image composition takes straight RGBA.
static func _straight_alpha(image: Image) -> Image:
	image.convert(Image.FORMAT_RGBA8)
	var bytes := image.get_data()
	for index: int in range(3, bytes.size(), 4):
		var alpha: int = bytes[index]
		if alpha == 0 or alpha == 255:
			continue
		var scale := 255.0 / alpha
		for channel: int in range(index - 3, index):
			bytes[channel] = mini(255, roundi(bytes[channel] * scale))
	return Image.create_from_data(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8, bytes)


static func compose(collection: Dictionary, region: Rect2 = Rect2(), progress: Callable = Callable()) -> Dictionary:
	if collection.has("error"):
		return _failed_picture(collection["error"])
	var data: Array[Dictionary] = collection["layers"]
	if data.is_empty():
		return {"image": Image.new(), "position": Vector2.ZERO}

	var limit: int = collection["limit"]
	if region.has_area() and not _can_render_rect(region, limit):
		return _failed_picture(SIZE_ERROR)
	var bounds := _pixel_bounds(region)
	if not bounds.has_area():
		for layer: Dictionary in data:
			var footprint := _layer_bounds(layer)
			bounds = bounds.merge(footprint) if bounds.has_area() else footprint
	if not bounds.has_area():
		return {"image": Image.new(), "position": Vector2.ZERO}
	if bounds.size.x > limit or bounds.size.y > limit:
		return _failed_picture(SIZE_ERROR)

	if data.size() == 1:
		var layer := data[0]
		var source: Image = layer["image"]
		var transform: Transform2D = layer["transform"]
		if _is_untransformed(transform, layer["modulation"]) and bounds == Rect2i(Vector2i(transform.origin), source.get_size()):
			return {"image": source.duplicate() as Image, "position": Vector2(bounds.position)}

	var output := Image.create_empty(bounds.size.x, bounds.size.y, false, Image.FORMAT_RGBA8)
	if output == null or output.is_empty():
		return _failed_picture(RENDER_ERROR)
	for index: int in range(data.size()):
		var layer := data[index]
		var covered := bounds.intersection(_layer_bounds(layer))
		if covered.has_area():
			_blend_layer(output, bounds.position, layer, covered)
		if progress.is_valid():
			progress.call(float(index + 1) / data.size())
	return {"image": output, "position": Vector2(bounds.position)}


static func _failed_picture(message: String) -> Dictionary:
	return {"image": Image.new(), "position": Vector2.ZERO, "error": message}


static func _can_render_rect(area: Rect2, limit: int) -> bool:
	# Keep pixel bounds representable before converting to the integer coordinates used by Images.
	const MAX_COORDINATE := 1073741823.0
	if not area.is_finite() or area.position.abs().length() > MAX_COORDINATE or area.end.abs().length() > MAX_COORDINATE:
		return false
	var size := _pixel_bounds(area).size
	return size.x <= limit and size.y <= limit


static func _blend_layer(output: Image, output_origin: Vector2i, layer: Dictionary, covered: Rect2i) -> void:
	var image: Image = layer["image"]
	var transform: Transform2D = layer["transform"]
	var modulation: Color = layer["modulation"]
	if _is_untransformed(transform, modulation):
		if image.get_format() != output.get_format():
			image = image.duplicate() as Image
			image.convert(output.get_format())
		var source := Rect2i(covered.position - Vector2i(transform.origin), covered.size)
		output.blend_rect(image, source, covered.position - output_origin)
		return
	var inverse := transform.affine_inverse()
	var source_bounds := Rect2i(Vector2i.ZERO, image.get_size())
	for y: int in range(covered.position.y, covered.end.y):
		for x: int in range(covered.position.x, covered.end.x):
			var sample := Vector2i((inverse * (Vector2(x, y) + Vector2(0.5, 0.5))).floor())
			if source_bounds.has_point(sample):
				var color := image.get_pixelv(sample) * modulation
				if color.a > 0.0:
					var target := Vector2i(x, y) - output_origin
					output.set_pixelv(target, output.get_pixelv(target).blend(color))


static func _is_untransformed(transform: Transform2D, modulation: Color) -> bool:
	return transform.x == Vector2.RIGHT and transform.y == Vector2.DOWN and transform.origin == transform.origin.floor() and modulation == Color.WHITE


static func _layer_bounds(layer: Dictionary) -> Rect2i:
	var image: Image = layer["image"]
	var transform: Transform2D = layer["transform"]
	return _pixel_bounds(transform * Rect2(Vector2.ZERO, Vector2(image.get_size())))


static func _pixel_bounds(area: Rect2) -> Rect2i:
	var start := Vector2i(area.position.floor())
	return Rect2i(start, Vector2i(area.end.ceil()) - start)
