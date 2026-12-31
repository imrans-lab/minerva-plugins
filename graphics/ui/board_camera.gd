extends Node
## Takes pictures of the board, or of some objects on it, without the dots and frames.
## It uses ordinary viewports, made once. (The graphics editor v2 opened a new
## connection to the graphics card for each brush stroke and crashed when they ran out.)

const BoardArea = preload("board_area.gd")
const BoardCamera = preload("board_camera.gd")
const BoardItem = preload("board_item.gd")
const BoardPicture = preload("board_picture.gd")
const BoardPose = preload("board_pose.gd")
const PenBoard = preload("board.gd")
const PenLayer = preload("layer.gd")
const ShotContent = preload("shot_content.gd")

## Bits of `visibility_layer`: what the person sees, and what only the camera sees.
const SEEN: int = 1
const FOR_CAMERA: int = 2

## The picture generator makes each picture it gets square, so this one is square already.
## How far a colour may be from another that counts as the same.
const ALIKE: float = 0.12
const POSE_PIXELS: int = 1024
## Half the width of a limb in a picture of 512 pixels, as OpenPose draws it.
const POSE_LIMB: float = 4.0 / 512.0
const POSE_MARGIN: float = 0.08
## The same for a small person in a shot, in metres of that person.
const THICKEST: float = 0.055
## Behind see-through pictures for the picture generator.
const PAPER: Color = Color(0.82, 0.82, 0.82)

## Its viewports are being used until the next frame is drawn.
var _is_taking: bool = false
## Draw at once instead of with the next frame.
var _is_at_once: bool = false
var _taken: Image = null
var _now: BoardCamera = null
var _board: PenBoard = null
var _shot: SubViewport = SubViewport.new()
var _second: SubViewport = SubViewport.new()
var _sheet: ColorRect = ColorRect.new()
var _stage: SubViewport = SubViewport.new()
var _people: Node2D = Node2D.new()
var _paper: ColorRect = ColorRect.new()


func use(board: PenBoard, is_for_now: bool = false) -> void:
	_board = board
	if not is_for_now:
		_now = BoardCamera.new()
		add_child(_now)
		_now.use(board, true)
	board.get_viewport().canvas_cull_mask = ~FOR_CAMERA & 0xffffffff
	board.visibility_layer = SEEN | FOR_CAMERA
	for viewport: SubViewport in [_shot, _second, _stage]:
		viewport.transparent_bg = true
		viewport.disable_3d = true
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		add_child(viewport)
	_shot.world_2d = board.get_world_2d()
	_shot.msaa_2d = Viewport.MSAA_4X
	# Never resized: that would be drawn a frame later only, see `shoot_now`.
	_sheet.size = Vector2.ONE
	_sheet.material = ShaderMaterial.new()
	_sheet.material.shader = preload("alike.gdshader")
	_second.add_child(_sheet)
	_stage.msaa_2d = Viewport.MSAA_4X
	_stage.add_child(_paper)
	_stage.add_child(_people)


## Everything one sees in this part of the board.
func shoot_all(part: Rect2, size: Vector2i) -> Image:
	await _my_turn()
	_shot.canvas_cull_mask = SEEN
	return await _shoot(part, size)


## Everything one sees in this part of the board, for a file, and without waiting for the
## next frame: Minerva asks for some pictures in a way that allows no waiting.
## It has viewports of its own for that, because others may be waiting for theirs.
func shoot_now(part: Rect2, size: Vector2i) -> Image:
	_now._is_at_once = true
	_now._take(part, size)
	_now._is_at_once = false
	var taken := _now._taken
	_now._taken = null
	return taken


func _take(part: Rect2, size: Vector2i) -> void:
	_taken = await for_file(await shoot_all(part, size))


## Only these objects of one layer, at full strength. `part` is on that layer.
func shoot(items: Array[BoardItem], part: Rect2, size: Vector2i) -> Image:
	await _my_turn()
	if not items.all(func(item: Variant) -> bool: return is_instance_valid(item) and item.is_inside_tree()):
		_is_taking = false # They were deleted while this waited.
		return BoardArea.empty(size)
	var layer := items[0].get_parent() as PenLayer
	_shot.canvas_cull_mask = FOR_CAMERA
	layer.visibility_layer |= FOR_CAMERA
	for item: BoardItem in items:
		item.visibility_layer |= FOR_CAMERA
	var picture := await _shoot(Rect2(part.position + layer.position, part.size), size)
	layer.visibility_layer = SEEN
	for item: BoardItem in items:
		item.visibility_layer &= ~FOR_CAMERA
	if layer.opacity < 1.0:
		return await _develop(picture, Color.BLACK, 1.0 / maxf(layer.opacity, 0.004))
	return picture


## Objects from any layers, in front of a colour that may be see-through. `part` is on
## the board and may have other proportions than `size`.
func shoot_on(items: Array[BoardItem], part: Rect2, size: Vector2i, paper: Color) -> Image:
	var shots: Array[Node] = []
	for layer: PenLayer in _board.get_children():
		var here: Array[BoardItem] = []
		here.assign(items.filter(func(item: BoardItem) -> bool: return item.get_parent() == layer))
		if here.is_empty():
			continue
		var strength := layer.opacity
		var shot := TextureRect.new()
		shot.texture = ImageTexture.create_from_image(await shoot(here, Rect2(part.position - layer.position, part.size), size))
		shot.material = ShaderMaterial.new()
		shot.material.shader = preload("picture.gdshader")
		shot.self_modulate.a = strength
		shots.append(shot)
	return await _shoot_stage(paper, size, shots)


## Objects that are on no layer, which are freed after it. `part` is where they lie.
func shoot_loose(items: Array[BoardItem], part: Rect2, size: Vector2i) -> Image:
	var scale := Vector2(size) / part.size
	var holder := Node2D.new()
	holder.transform = Transform2D(0.0, scale, 0.0, -part.position * scale)
	for item: BoardItem in items:
		holder.add_child(item)
	return await _shoot_stage(Color.TRANSPARENT, size, [holder] as Array[Node])


## What the picture generator gets to change a part of a picture: a square of it with
## what is around, and with the changes made before.
func shoot_around(crop: Rect2, items: Array[BoardItem]) -> Image:
	var picture := await shoot_on(items, crop, Vector2i.ONE * POSE_PIXELS, RenderingServer.get_default_clear_color())
	picture.convert(Image.FORMAT_RGB8)
	return picture


## An image that lies over this picture just as its mask does, seen in this part of the board.
func shoot_over(under: BoardPicture, image: Image, part: Rect2, size: Vector2i) -> Image:
	var over := BoardPicture.make(image, under.box)
	over.angle = under.angle
	var scale := Vector2(size) / part.size
	var holder := Node2D.new()
	holder.transform = Transform2D(0.0, scale, 0.0, ((under.get_parent() as PenLayer).position - part.position) * scale)
	holder.add_child(over)
	return await _shoot_stage(Color.TRANSPARENT, size, [holder] as Array[Node])


## Where this area lies on a picture, in the pixels of the picture.
func area_on(picture: BoardPicture, area: BoardArea) -> Image:
	var size := picture.image.get_size()
	var over := BoardPicture.make(area.image, area.box, area.texture())
	over.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var holder := Node2D.new()
	holder.transform = (Transform2D(0.0, Vector2(size) / picture.box.size, 0.0, Vector2.ZERO) * Transform2D(0.0, -picture.box.position)
		* picture.turn().affine_inverse() * Transform2D(0.0, -(picture.get_parent() as PenLayer).position))
	holder.add_child(over)
	return await _shoot_stage(Color.TRANSPARENT, size, [holder] as Array[Node])


## White a little beyond the mask, with the same soft edge as `masked`, on black.
func widened(mask: Image) -> Image:
	var white := Image.create(mask.get_width(), mask.get_height(), false, Image.FORMAT_RGB8)
	white.fill(Color.WHITE)
	var wide := await masked(white, mask)
	wide.convert(Image.FORMAT_RGB8)
	return wide


## The picture only where the mask is, with a soft edge.
func masked(picture: Image, mask: Image) -> Image:
	var shown := TextureRect.new()
	shown.texture = ImageTexture.create_from_image(picture)
	shown.material = ShaderMaterial.new()
	shown.material.shader = preload("masked.gdshader")
	shown.material.set_shader_parameter("mask", ImageTexture.create_from_image(mask))
	return await _shoot_stage(Color.TRANSPARENT, picture.get_size(), [shown] as Array[Node])


func _shoot_stage(paper: Color, size: Vector2i, shown_on_it: Array[Node]) -> Image:
	await _my_turn()
	for shown: Node in shown_on_it:
		_people.add_child(shown)
	_paper.color = paper
	_paper.size = size
	_stage.size = size
	var picture := await _picture_of(_stage)
	for shown: Node in _people.get_children():
		shown.free()
	return picture


## As other programs want it: colours not multiplied by their alpha.
func for_file(picture: Image) -> Image:
	return await _develop(picture, Color.BLACK, -1.0)


## These people as OpenPose draws them, on black, with nothing else.
## Alone they fill a square picture; with a `frame` on the board they are where they are in it.
func shoot_poses(poses: Array[BoardPose], frame: Rect2 = Rect2(), pixels: Vector2i = Vector2i.ONE * POSE_PIXELS) -> Image:
	var around := Rect2()
	for pose: BoardPose in poses:
		var box := pose.covers()
		box.position += (pose.get_parent() as PenLayer).position
		around = box if pose == poses[0] else around.merge(box)
	var side := maxf(around.size.x, around.size.y) * (1.0 + POSE_MARGIN * 2.0)
	var scale := POSE_PIXELS / side
	var corner := around.get_center() - Vector2.ONE * side * 0.5
	if frame.has_area():
		scale = pixels.x / frame.size.x
		corner = frame.position
	var people: Array[Node] = []
	for pose: BoardPose in poses:
		var place := (pose.get_parent() as PenLayer).position - corner
		var plain := pose.copy(Transform2D(0.0, Vector2.ONE * scale, 0.0, place * scale), 1.0) as BoardPose
		plain.color = Color.WHITE
		plain.has_rim = false
		plain.limb = POSE_LIMB * POSE_PIXELS
		if frame.has_area():
			# As wide as always, or the generator, which makes the picture smaller, loses them.
			plain.limb = minf(POSE_LIMB * pixels.x, pose.metre * scale * THICKEST)
		people.append(plain)
	var picture := await _shoot_stage(Color.BLACK, pixels, people)
	picture.convert(Image.FORMAT_RGB8)
	return picture


## One character and a pose, both in the frame of the picture that is wanted, squeezed into
## squares. Tried on 2026-12-28: in a picture a little higher than wide the character keeps
## looks and pose, in a square one it loses its looks, in a wide one it gets stretched.
func shoot_posing(items: Array[BoardItem], pose: BoardPose, pixels: Vector2i) -> Array[Image]:
	var around := Rect2()
	var paper := PAPER
	for item: BoardItem in items:
		var box := item.covers()
		if item is BoardPicture and item.angle == 0.0:
			var image := (item as BoardPicture).image
			var shown := ShotContent.without_plain_edges(image)
			var its_paper := BoardArea.paper_of(image)
			paper = its_paper if its_paper.a > 0.0 and shown.size != image.get_size() else paper
			box = Rect2(box.position + Vector2(shown.position) * (item as BoardPicture).unit(), Vector2(shown.size) * (item as BoardPicture).unit())
		box.position += (item.get_parent() as PenLayer).position
		around = box if item == items[0] else around.merge(box)
	var person := pose.covers()
	person.position += (pose.get_parent() as PenLayer).position
	var pictures: Array[Image] = [
		await shoot_on(items, _with_air(around, pixels), Vector2i.ONE * POSE_PIXELS, paper),
		await shoot_poses([pose] as Array[BoardPose], _with_air(person, pixels), pixels)]
	pictures[0].convert(Image.FORMAT_RGB8)
	pictures[1].resize(POSE_PIXELS, POSE_PIXELS, Image.INTERPOLATE_LANCZOS)
	return pictures


func _with_air(part: Rect2, pixels: Vector2i) -> Rect2:
	var size := Vector2(pixels) * maxf(part.size.x * 1.15 / pixels.x, part.size.y * 1.35 / pixels.y)
	return Rect2(part.get_center() - size * 0.5, size)


## What the picture generator gets for a shot, all squeezed into squares as it wants them:
## the scene, all characters side by side, and the skeletons at their places. Tried on
## 2026-12-28: so it keeps the scene and two people with their places, sizes and poses.
func shoot_shot(content: ShotContent, pixels: Vector2i) -> Array[Image]:
	var pictures: Array[Image] = []
	if not content.scene.is_empty():
		# Drawings are made on the dark board, so its colour goes with them.
		var paper: Color = RenderingServer.get_default_clear_color() if content.has_drawing() else PAPER
		pictures.append(await shoot_on(content.scene, content.frame, pixels, paper))
	var looks := content.looks()
	if not looks.is_empty():
		pictures.append(await _side_by_side(looks))
	if not content.people.is_empty():
		pictures.append(await shoot_poses(content.people, content.frame, pixels))
	for picture: Image in pictures:
		picture.convert(Image.FORMAT_RGB8)
		if picture.get_size() != Vector2i.ONE * POSE_PIXELS:
			picture.resize(POSE_PIXELS, POSE_PIXELS, Image.INTERPOLATE_LANCZOS)
	return pictures


## Characters in one picture, each as large as its share allows and without empty edges.
func _side_by_side(looks: Array[BoardPicture]) -> Image:
	var sheet := Image.create(POSE_PIXELS, POSE_PIXELS, false, Image.FORMAT_RGBA8)
	var share := Vector2i(POSE_PIXELS / looks.size(), POSE_PIXELS)
	for i: int in looks.size():
		var part := looks[i].covers()
		part.position += (looks[i].get_parent() as PenLayer).position
		var pixel := maxf(part.size.x, part.size.y) / POSE_PIXELS
		var picture := await shoot_on([looks[i]] as Array[BoardItem], part, Vector2i((part.size / pixel).round()).max(Vector2i.ONE), PAPER)
		sheet.fill_rect(Rect2i(Vector2i(share.x * i, 0), share), picture.get_pixel(0, 0))
		picture = picture.get_region(ShotContent.without_plain_edges(picture))
		var fit := minf(float(share.x) / picture.get_width(), float(share.y) / picture.get_height())
		var size := Vector2i(Vector2(picture.get_size()) * fit).max(Vector2i.ONE)
		picture.resize(size.x, size.y, Image.INTERPOLATE_LANCZOS)
		sheet.blit_rect(picture, Rect2i(Vector2i.ZERO, size), Vector2i(share.x * i, 0) + (share - size) / 2)
	return sheet


## White where the picture has nearly this colour.
func find_alike(picture: Image, color: Color, tolerance: float = ALIKE, or_empty: bool = false) -> Image:
	var look := _sheet.material as ShaderMaterial
	look.set_shader_parameter("tolerance", tolerance)
	look.set_shader_parameter("or_empty", or_empty)
	var found := await _develop(picture, color, 0.0)
	look.set_shader_parameter("or_empty", false)
	return found


func _shoot(part: Rect2, size: Vector2i) -> Image:
	_shot.size = size
	var scale := Vector2(size) / part.size
	_shot.canvas_transform = Transform2D(0.0, scale, 0.0, -part.position * scale)
	return await _picture_of(_shot)


func _develop(picture: Image, color: Color, gain: float) -> Image:
	await _my_turn()
	_second.size = picture.get_size()
	_second.canvas_transform = Transform2D(0.0, Vector2(picture.get_size()), 0.0, Vector2.ZERO)
	var look := _sheet.material as ShaderMaterial
	look.set_shader_parameter("picture", ImageTexture.create_from_image(picture))
	look.set_shader_parameter("wanted", Vector4(color.r, color.g, color.b, color.a))
	look.set_shader_parameter("gain", gain)
	var developed := await _picture_of(_second)
	look.set_shader_parameter("picture", null)
	return developed


## Two pictures asked for at the same time would get each other's settings.
func _my_turn() -> void:
	if _is_at_once:
		return
	while _is_taking:
		await RenderingServer.frame_post_draw
	_is_taking = true


func _picture_of(viewport: SubViewport) -> Image:
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	if _is_at_once:
		RenderingServer.force_draw(false)
	else:
		await RenderingServer.frame_post_draw
		while _now._is_at_once: # That draws at once too, without what was only just put there.
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
	var picture := viewport.get_texture().get_image()
	picture.convert(Image.FORMAT_RGBA8)
	if not _is_at_once:
		_is_taking = false
	return picture
