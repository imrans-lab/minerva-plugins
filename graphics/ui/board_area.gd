extends RefCounted
## A chosen part of the board, of any form: a mask of pixels that lies on the board.
## All its work is done by Godot's own image functions, because GDScript would be far
## too slow for each pixel.

const BoardArea = preload("board_area.gd")
const BoardPicture = preload("board_picture.gd")

enum Mode { REPLACE, ADD, SUBTRACT, INTERSECT }

const LARGEST: int = 4096
## How many pixels the soft edges of a thing are wide.
const SOFT_EDGE: int = 3
## A gap in a thing is at least this part of the width of the picture.
const SMALLEST_GAP: int = 100

## White where chosen, otherwise fully transparent.
var image: Image = null
## Where it lies on the board.
var box: Rect2 = Rect2()

## The picture whose thing was chosen as a whole, and the plain colour around the thing.
var sheet: BoardPicture = null
var paper: Color = Color.TRANSPARENT

var _texture: ImageTexture = null


func _init(where: Rect2, unit: float) -> void:
	var size := Vector2i((where.size / unit).ceil()).clamp(Vector2i.ONE, Vector2i.ONE * LARGEST)
	image = empty(size)
	box = Rect2(where.position, Vector2(size) * maxf(unit, maxf(where.size.x, where.size.y) / LARGEST))


static func empty(size: Vector2i) -> Image:
	return Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)


func unit() -> float:
	return box.size.x / image.get_width()


## The same area elsewhere, which needs no new mask.
func moved_by(way: Vector2) -> BoardArea:
	var other := BoardArea.new(Rect2(Vector2.ZERO, Vector2.ONE), 1.0)
	other.image = image
	other.box = Rect2(box.position + way, box.size)
	return other


## Only the area that is shown needs a texture; Undo keeps many others.
func forget_texture() -> void:
	_texture = null


func texture() -> Texture2D:
	if _texture == null:
		_texture = ImageTexture.create_from_image(image)
	return _texture


## The part of the board that is chosen, as a box; without area when nothing is.
func bounds() -> Rect2:
	var used := image.get_used_rect()
	return Rect2(box.position + Vector2(used.position) * unit(), Vector2(used.size) * unit())


## Chooses the inside of a line around places on the board.
func fill_inside(places: PackedVector2Array) -> void:
	var rows: Dictionary = {}
	for i: int in places.size():
		var a := (places[i] - box.position) / unit()
		var b := (places[(i + 1) % places.size()] - box.position) / unit()
		if a.y > b.y:
			var c := a
			a = b
			b = c
		for y: int in range(maxi(ceili(a.y - 0.5), 0), mini(ceili(b.y - 0.5), image.get_height())):
			if y not in rows:
				rows[y] = PackedFloat32Array()
			rows[y].append(lerpf(a.x, b.x, (y + 0.5 - a.y) / (b.y - a.y)))
	for y: int in rows:
		var crossings: PackedFloat32Array = rows[y]
		crossings.sort()
		for i: int in range(0, crossings.size() - 1, 2):
			var left := roundi(crossings[i])
			image.fill_rect(Rect2i(left, y, roundi(crossings[i + 1]) - left, 1), Color.WHITE)


## Chooses the part of a white picture on empty ground that hangs together with this pixel.
## Works with runs of white pixels, not with single ones.
func fill_from(white: Image, start: Vector2i, grows: bool = true) -> void:
	var width := white.get_width()
	var gray := white.duplicate() as Image
	gray.convert(Image.FORMAT_L8)
	var bytes := gray.get_data()
	var rows: Array[PackedInt32Array] = []
	for y: int in white.get_height():
		var runs := PackedInt32Array()
		var end := y * width
		var row_end := end + width
		while true:
			var from := bytes.find(255, end)
			if from < 0 or from >= row_end:
				break
			end = bytes.find(0, from)
			if end < 0 or end > row_end:
				end = row_end
			runs.append(from - y * width)
			runs.append(end - y * width)
			if end == row_end:
				break
		rows.append(runs)
	var waiting: Array[Vector2i] = []
	for i: int in range(0, rows[start.y].size(), 2):
		if rows[start.y][i] <= start.x and start.x < rows[start.y][i + 1]:
			waiting.append(Vector2i(i, start.y))
	var seen: Dictionary = {}
	while not waiting.is_empty():
		var run: Vector2i = waiting.pop_back()
		if run in seen:
			continue
		seen[run] = true
		var from := rows[run.y][run.x]
		var to := rows[run.y][run.x + 1]
		image.fill_rect(Rect2i(from, run.y, to - from, 1), Color.WHITE)
		for y: int in [run.y - 1, run.y + 1]:
			if y >= 0 and y < rows.size():
				for i: int in range(0, rows[y].size(), 2):
					if rows[y][i] < to and rows[y][i + 1] > from:
						waiting.append(Vector2i(i, y))
	if not grows:
		return
	# One pixel more, into the soft edges of the lines around it.
	var inner: Image = image.duplicate()
	for way: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		image.blit_rect_mask(inner, inner, Rect2i(Vector2i.ZERO, inner.get_size()), way)


## Chooses the thing at this pixel: what hangs together there and is not the paper around
## it. `alike` is white where the picture has the colour of the paper, `nearly` also where
## it only comes near to it, as in the soft edges of the thing. `gaps`, if any, is white
## where it has just that colour, also inside of the thing, as between two legs.
func fill_thing(alike: Image, nearly: Image, gaps: Image, pixel: Vector2i) -> void:
	# With a rim, so that the paper on all sides hangs together.
	var all := Rect2i(Vector2i.ZERO, alike.get_size() + Vector2i(2, 2))
	var around := BoardArea.new(Rect2(all), 1.0)
	around.fill_from(_with_rim(alike), Vector2i.ZERO, false)
	var gone := around.image
	if gaps != null:
		gaps = _with_rim(gaps)
		# Only what is left of them when they shrink; a few pixels alone are part of the thing.
		var least := maxi(alike.get_width() / SMALLEST_GAP / 2, 1)
		var real := _all_but(_grown(_all_but(gaps), least))
		real = _grown(real, least, gaps)
		gone.blit_rect_mask(real, real, all, Vector2i.ZERO)
	gone = _grown(gone, SOFT_EDGE, _with_rim(nearly))
	fill_from(_all_but(gone).get_region(all.grow(-1)), pixel, false)


## A white picture on empty ground, wider by some pixels, but only where `within` is white.
static func _grown(white: Image, by: int, within: Image = null) -> Image:
	var all := Rect2i(Vector2i.ZERO, white.get_size())
	for step: int in by:
		var wider := white.duplicate() as Image
		for way: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			wider.blit_rect_mask(white, white, all, way)
		if within != null:
			var kept := empty(all.size)
			kept.blit_rect_mask(within, wider, all, Vector2i.ZERO)
			wider = kept
		white = wider
	return white


static func _all_but(white: Image) -> Image:
	var others := empty(white.get_size())
	others.fill(Color.WHITE)
	others.blit_rect_mask(empty(white.get_size()), white, Rect2i(Vector2i.ZERO, white.get_size()), Vector2i.ZERO)
	return others


static func _with_rim(white: Image) -> Image:
	var wider := empty(white.get_size() + Vector2i(2, 2))
	wider.fill(Color.WHITE)
	wider.blit_rect(white, Rect2i(Vector2i.ZERO, white.get_size()), Vector2i.ONE)
	return wider


## This area together with a newer one.
func joined(newer: BoardArea, mode: Mode) -> BoardArea:
	if mode == Mode.REPLACE:
		return newer
	var both := BoardArea.new(box.merge(newer.box), minf(unit(), newer.unit()))
	both.sheet = sheet
	both.paper = paper
	var size := both.image.get_size()
	var all := Rect2i(Vector2i.ZERO, size)
	var old := mask_for(both.box, size)
	var new := newer.mask_for(both.box, size)
	match mode:
		Mode.ADD:
			both.image = old
			both.image.blit_rect_mask(new, new, all, Vector2i.ZERO)
		Mode.SUBTRACT:
			both.image = old
			both.image.blit_rect_mask(empty(size), new, all, Vector2i.ZERO)
		Mode.INTERSECT:
			both.image.blit_rect_mask(old, new, all, Vector2i.ZERO)
	return both


## The mask for a picture of this part of the board.
func mask_for(part: Rect2, size: Vector2i) -> Image:
	var mask := empty(Vector2i((part.size / unit()).round()).max(Vector2i.ONE))
	mask.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i(((box.position - part.position) / unit()).round()))
	if mask.get_size() != size:
		mask.resize(size.x, size.y, Image.INTERPOLATE_NEAREST)
	return mask


## Fills what something round covers on its way between two pixels.
static func fill_way(on: Image, a: Vector2, b: Vector2, radius: float, color: Color) -> void:
	var way := b - a
	for y: int in range(maxi(floori(minf(a.y, b.y) - radius), 0), mini(ceili(maxf(a.y, b.y) + radius) + 1, on.get_height())):
		# The row through the round ends, and between them.
		var left := INF
		var right := -INF
		for middle: Vector2 in [a, b]:
			var up := y + 0.5 - middle.y
			if absf(up) < radius:
				var half := sqrt(radius * radius - up * up)
				left = minf(left, middle.x - half)
				right = maxf(right, middle.x + half)
		if way.length_squared() > 0.01:
			var side := way.normalized().orthogonal() * radius
			for line: Array in [[a + side, b + side], [a - side, b - side]]:
				if (line[0].y > y + 0.5) != (line[1].y > y + 0.5):
					var x := lerpf(line[0].x, line[1].x, (y + 0.5 - line[0].y) / (line[1].y - line[0].y))
					left = minf(left, x)
					right = maxf(right, x)
		if right > left:
			on.fill_rect(Rect2i(roundi(left), y, roundi(right) - roundi(left), 1), color)


## The plain colour around what a picture shows, or see-through when there is none.
static func paper_of(picture: Image) -> Color:
	var small := picture.duplicate() as Image
	small.resize(64, 64, Image.INTERPOLATE_BILINEAR)
	var rim := PackedColorArray()
	for i: int in range(1, 63):
		rim.append_array([small.get_pixel(i, 1), small.get_pixel(i, 62), small.get_pixel(1, i), small.get_pixel(62, i)])
	var best := Color.TRANSPARENT
	var most := 0
	for i: int in range(0, rim.size(), 31):
		var alike := 0
		for color: Color in rim:
			alike += int(_distance(color, rim[i]) < 0.1)
		if alike > most:
			most = alike
			best = rim[i]
	return best if best.a > 0.99 and most > rim.size() * 0.8 else Color.TRANSPARENT


static func _distance(a: Color, b: Color) -> float:
	return Vector4(a.r - b.r, a.g - b.g, a.b - b.b, a.a - b.a).length()
