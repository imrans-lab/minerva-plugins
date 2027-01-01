extends RefCounted
## Turns English text into a rough sequence of timed mouth shapes.
##
## This is spelling-based guesswork that makes her lips move plausibly; it is
## not lip sync. Real timing should come from the voice service's phonemes.


class Beat:
	var shape: StringName
	var seconds: float

	func _init(p_shape: StringName, p_seconds: float) -> void:
		shape = p_shape
		seconds = p_seconds


const VOWEL_SECONDS: float = 0.13
const LIP_SECONDS: float = 0.07
## Time a consonant with no shape of its own adds to the shape before it.
const HOLD_SECONDS: float = 0.045
const PAUSE_SECONDS: float = 0.18

const _VOWEL_PAIRS: Dictionary[String, StringName] = {
	"ee": &"ee", "ea": &"ee", "ai": &"ee", "ay": &"ee", "ey": &"ee",
	"oo": &"oo", "ou": &"oo", "ow": &"oo", "oa": &"oo",
}
const _VOWELS: Dictionary[String, StringName] = {"a": &"aa", "e": &"ee", "i": &"ee", "o": &"oo", "u": &"oo"}
const _LIPS: Dictionary[String, StringName] = {"m": &"mbp", "b": &"mbp", "p": &"mbp", "f": &"fv", "v": &"fv", "w": &"oo"}


static func beats(text: String) -> Array[Beat]:
	var out: Array[Beat] = []
	var word: String = ""
	for character: String in text.to_lower() + " ":
		if character >= "a" and character <= "z":
			word += character
			continue
		_add_word(out, word)
		word = ""
		if character in ",.;:!?":
			_add(out, &"rest", PAUSE_SECONDS)
	return out


static func _add_word(out: Array[Beat], word: String) -> void:
	var i: int = 0
	while i < word.length():
		var letter: String = word[i]
		var pair: String = word.substr(i, 2)
		var is_last: bool = i == word.length() - 1
		if _VOWEL_PAIRS.has(pair):
			_add(out, _VOWEL_PAIRS[pair], VOWEL_SECONDS)
			i += 2
		elif pair == "ph":
			_add(out, &"fv", LIP_SECONDS)
			i += 2
		elif letter == "i" and (word == "i" or _has_magic_e(word, i)):
			# A long "i" opens and then closes toward "ee".
			_add(out, &"aa", VOWEL_SECONDS)
			_add(out, &"ee", LIP_SECONDS)
			i += 1
		elif letter == "e" and is_last and _has_vowel_before(word, i):
			i += 1  # a silent final "e", as in "like"; "the" keeps its only vowel
		elif letter == "y" and is_last:
			_add(out, &"ee", VOWEL_SECONDS)
			i += 1
		elif _VOWELS.has(letter):
			_add(out, _VOWELS[letter], VOWEL_SECONDS)
			i += 1
		elif _LIPS.has(letter):
			_add(out, _LIPS[letter], LIP_SECONDS)
			i += 1
		else:
			if not out.is_empty():
				out[-1].seconds += HOLD_SECONDS
			i += 1


## True for the "i" in words like "like" and "time": consonant, then a final "e".
static func _has_magic_e(word: String, i: int) -> bool:
	return i == word.length() - 3 and word[i + 2] == "e" and not _VOWELS.has(word[i + 1])


static func _has_vowel_before(word: String, i: int) -> bool:
	for j: int in i:
		if _VOWELS.has(word[j]):
			return true
	return false


static func _add(out: Array[Beat], shape: StringName, seconds: float) -> void:
	if not out.is_empty() and out[-1].shape == shape:
		out[-1].seconds += seconds
	else:
		out.append(Beat.new(shape, seconds))
