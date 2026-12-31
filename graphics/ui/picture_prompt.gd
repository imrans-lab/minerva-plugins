extends RefCounted
## Writes what the picture generator needs to hear besides one's own words. Tried on
## 2026-12-28: it follows a skeleton, but keeps the clothes only when they are named, and
## takes over the skeleton's colours unless one tells it not to.

const PicturePrompt = preload("picture_prompt.gd")
const ShotContent = preload("shot_content.gd")

## What a picture on the board is, as far as that is known. The numbers are in saved boards.
enum Role { CHARACTER = 0, BACKGROUND = 4 }


## What must be said about a pose besides one's own words.
static func about_pose(number: int, people: int) -> String:
	var image := "image %d" % number
	return "%s. %s only gives the pose, ignore its colours and do not draw it." % [
		_first_large(_pose("the person" if people == 1 else "the people", image, people)), _first_large(image)]


## For a shot (see `ShotContent`): the pictures are its scene, if it has one, then the
## characters side by side, then the skeletons.
static func write_shot(content: ShotContent) -> String:
	var said: Array[String] = []
	var looks := content.looks()
	var count := looks.size()
	var is_rough := content.is_rough()
	var has_scene := not content.scene.is_empty()
	var sheet := "image %d" % (2 if has_scene else 1)
	var names: Array[String] = []
	if count > 0:
		said.append("Put the %s from %s into %s." % ["character" if count == 1 else "%d characters" % count, sheet,
			"the scene of image 1" if has_scene else "one picture"])
	if has_scene and is_rough:
		said.append("Image 1 is a rough collage of a scene. Make one finished picture of it, with everything at the same place and in the same size.")
		said.append("Pictures pasted into the scene become a natural part of it: their plain backgrounds disappear and the scene goes on behind them.")
		if content.has_drawing():
			said.append("Things roughly drawn with lines become finished things in the style of the scene, without the lines.")
		said.append("Keep everything else exactly as it is.")
	elif has_scene:
		said.append("Keep the scene of image 1 exactly as it is.")
	for i: int in count:
		var side := _side(i, count)
		var about := looks[i].about.strip_edges().trim_suffix(".")
		names.append("the " + short_name(about) if about != "" else "the character" if count == 1 else "the %s character of %s" % [side, sheet])
		if about != "":
			said.append(("%s shows %s." % [_first_large(sheet), about]) if count == 1
				else "The %s character of %s is %s." % [side, sheet, about])
	var crowd := content.people.size()
	if crowd > 0:
		var poses := "image %d" % (int(has_scene) + int(count > 0) + 1)
		var takes: Array[String] = []
		for i: int in crowd:
			var who := names[looks.find(content.cast[i])] if content.cast[i] != null else "a person" if crowd == 1 else "another person"
			takes.append("%s takes the place, size and pose of the %sskeleton" % [who, _side(i, crowd) + " " if crowd > 1 else ""])
		said.append("%s shows where %s, as %s in the same frame as the picture: %s, with head, arms, hands, legs and feet where the skeleton has them." % [
			_first_large(poses), "the person is and the pose" if crowd == 1 else "they are and their poses",
			"a skeleton" if crowd == 1 else "%d skeletons" % crowd, ", ".join(takes)])
		said.append("Do not draw the skeleton%s, ignore %s colours." % ["" if crowd == 1 else "s", "its" if crowd == 1 else "their"])
	if count > 0:
		said.append("Same face, same clothes, same drawing style." if count == 1 else "Same faces, same clothes, same drawing style.")
	if not has_scene:
		said.append("Plain light grey background.")
	if crowd > 0 and not (has_scene and is_rough):
		said.append("Nobody else is in the picture.")
	return " ".join(said)


static func _side(i: int, count: int) -> String:
	if count == 2:
		return ["left", "right"][i]
	return ["first", "second", "third", "fourth", "fifth", "sixth"][mini(i, 5)] + " from the left"


## "a young adventurer: brown hair, red tunic" is a "young adventurer" from then on.
static func short_name(about: String) -> String:
	var first := about
	for end: String in [":", ",", ".", ";", " with ", " in "]:
		first = first.get_slice(end, 0)
	first = first.strip_edges()
	for article: String in ["a ", "an ", "the "]:
		if first.to_lower().begins_with(article):
			first = first.substr(article.length())
			break
	return first


static func _pose(who: String, image: String, people: int) -> String:
	if people > 1:
		return "%s take the poses of the %d skeletons in %s, each with head, arms, hands, legs and feet where its skeleton has them" % [who, people, image]
	return "%s takes the pose of the skeleton in %s, with head, arms, hands, legs and feet where the skeleton has them" % [who, image]


static func _first_large(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)


## Beside a plain wall or sky the generator writes letters when it hears nothing. Tried on
## 2026-12-30 with the same seeds: these words cure that, but take detail out of rich
## scenes, which go on well without any. `add` is what comes on the left, top, right, bottom.
static func for_extension(picture: Image, add: Array) -> String:
	var size := picture.get_size()
	var deep := maxi(mini(size.x, size.y) / 32, 4)
	var strips: Array[Rect2i] = [Rect2i(0, 0, deep, size.y), Rect2i(0, 0, size.x, deep),
		Rect2i(size.x - deep, 0, deep, size.y), Rect2i(0, size.y - deep, size.x, deep)]
	for side: int in 4:
		if add[side] > 0 and _is_plain(picture.get_region(strips[side])):
			return "The same scene, seen wider. The background simply continues in the same colours and style, plain and calm, with nothing added."
	return ""


## Is most of it nearly one colour?
static func _is_plain(strip: Image) -> bool:
	strip.resize(16, 16, Image.INTERPOLATE_LANCZOS)
	var colors: Array[Color] = []
	for i: int in 256:
		colors.append(strip.get_pixel(i % 16, i / 16))
	colors.sort_custom(func(a: Color, b: Color) -> bool: return a.get_luminance() < b.get_luminance())
	var usual := colors[128]
	return colors.filter(func(color: Color) -> bool:
		return Vector3(color.r - usual.r, color.g - usual.g, color.b - usual.b).length() < 0.1).size() > 205
