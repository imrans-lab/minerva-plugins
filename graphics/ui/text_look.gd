extends RefCounted
## Which font a text has, and whether it is bold, italic, underlined or struck
## through. A look is never changed; `with` gives another one.

const TextLook = preload("text_look.gd")

## Excalidraw's hand-drawn letters, which come with the program.
const HAND: String = "Hand-drawn"
## Whatever this computer uses for these.
const GENERIC: Dictionary[String, String] = {
	"Plain": "sans-serif", "Book": "serif", "Code": "monospace"}
## Letters are laid out at this size and scaled, because Godot's font sizes are whole numbers.
const LAYOUT_SIZE: int = 64
## Extra thickness for fonts without bold letters of their own, as a share of the letter size.
const THICKER: float = 0.18
const LEAN: float = 0.2

## Fonts in use. Godot shows white boxes for a font that nobody holds any more.
static var _fonts: Dictionary[String, Font] = {}

## The file of the hand-drawn font. Installed plugins have no imported fonts.
static var _virgil: PackedByteArray = PackedByteArray()

var font_name: String = HAND
var bold: bool = false
var italic: bool = false
var underline: bool = false
var strikethrough: bool = false


func with(property: String, value: Variant) -> TextLook:
	var other := TextLook.new()
	for name: String in ["font_name", "bold", "italic", "underline", "strikethrough"]:
		other.set(name, get(name))
	other.set(property, value)
	return other


func font() -> Font:
	var has_bold := bold and not _is_thickened()
	var key := "%s %s %s" % [font_name, has_bold, italic]
	if key not in _fonts:
		_fonts[key] = _hand() if font_name == HAND else _from_system(has_bold)
	return _fonts[key]


## How much to draw around the letters, at this letter size.
func outline(letters: float) -> int:
	return maxi(roundi(letters * THICKER), 1) if _is_thickened() else 0


## Lines under and through a row of letters: each a height below the row's top and
## a thickness, both as a share of the letter size.
func lines() -> Array[Vector2]:
	var ascent := font().get_ascent(LAYOUT_SIZE) / LAYOUT_SIZE
	var found: Array[Vector2] = []
	if underline:
		found.append(Vector2(ascent + 0.12, 0.06))
	if strikethrough:
		found.append(Vector2(ascent - 0.27, 0.06))
	return found


## Size of a text whose letters are 1 high.
func size_of(text: String) -> Vector2:
	return font().get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, LAYOUT_SIZE) / LAYOUT_SIZE


## The text with line breaks in place of spaces, where a line would get longer than this.
## Each character keeps its number, so the caret is found again.
func wrapped(text: String, longest: float) -> String:
	var shown := text
	var row_from := 0
	var last_space := -1
	for i: int in text.length() + 1:
		var is_end := i == text.length()
		if not is_end and text[i] != " " and text[i] != "\n":
			continue
		if last_space >= row_from and size_of(text.substr(row_from, i - row_from)).x > longest:
			shown[last_space] = "\n"
			row_from = last_space + 1
		last_space = i
		if not is_end and text[i] == "\n":
			row_from = i + 1
	return shown


## Draws the text from the place 0, 0 with letters of LAYOUT_SIZE.
func draw_text(on: CanvasItem, text: String, centred: bool, color: Color = Color.WHITE) -> void:
	var rows := text.split("\n")
	var widest := size_of(text).x * LAYOUT_SIZE
	for i: int in rows.size():
		var width := font().get_string_size(rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, LAYOUT_SIZE).x
		var left := (widest - width) * 0.5 if centred else 0.0
		var top := i * font().get_height(LAYOUT_SIZE)
		var start := Vector2(left, top + font().get_ascent(LAYOUT_SIZE))
		if outline(LAYOUT_SIZE) > 0:
			on.draw_string_outline(font(), start, rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, LAYOUT_SIZE, outline(LAYOUT_SIZE), color)
		on.draw_string(font(), start, rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, LAYOUT_SIZE, color)
		for line: Vector2 in lines():
			on.draw_rect(Rect2(left, top + line.x * LAYOUT_SIZE, width, line.y * LAYOUT_SIZE), color)


## Virgil has no bold letters, and some of the system's fonts have none either.
func _is_thickened() -> bool:
	if not bold or font_name == HAND:
		return bold
	var system_name: String = GENERIC.get(font_name, font_name)
	return OS.get_system_font_path(system_name, 700) == OS.get_system_font_path(system_name, 400)


func _hand() -> Font:
	if _virgil.is_empty():
		var folder: String = (get_script() as Script).resource_path.get_base_dir()
		_virgil = FileAccess.get_file_as_bytes(folder.path_join("fonts/Virgil.woff2"))
	var letters := FontFile.new()
	letters.data = _virgil
	letters.multichannel_signed_distance_field = true
	letters.msdf_size = 64
	letters.msdf_pixel_range = 12
	letters.generate_mipmaps = true
	# No fallback font here: its taller lines would move the text when typing ends.
	# Letters Virgil does not have come from the system's fonts.
	letters.allow_system_fallback = true
	if not italic:
		return letters
	var leaning := FontVariation.new()
	leaning.base_font = letters
	leaning.variation_transform = Transform2D(Vector2(1.0, LEAN), Vector2(0.0, 1.0), Vector2.ZERO)
	return leaning


func _from_system(has_bold: bool) -> Font:
	var letters := SystemFont.new()
	letters.font_names = [GENERIC.get(font_name, font_name)]
	letters.font_weight = 700 if has_bold else 400
	letters.font_italic = italic
	letters.multichannel_signed_distance_field = true
	letters.msdf_size = 64
	letters.msdf_pixel_range = 12
	letters.generate_mipmaps = true
	return letters
