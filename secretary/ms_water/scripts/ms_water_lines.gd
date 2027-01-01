extends RefCounted

const JsonNumbers = preload("json_numbers.gd")
const MsWaterSayAs = preload("ms_water_say_as.gd").MsWaterSayAs
const MsWaterSpeech = preload("ms_water_speech.gd")
## What she says in a "speak" cue, and when each word of it falls.
##
## A sentence is a voice style and its text, with *marked* words to highlight in her speech bubble;
## the marks are taken out before the text goes to the voice. Its words are the text's
## space-separated words, as voice-service counts them, so its word timings line up by position.
## Pure rules: no nodes, no clock.

## The voice's styles, and the emotion each one gives her face. The one table of both.
const EMOTION_OF_STYLE: Dictionary[String, String] = {
	"neutral": "neutral", "encouraging": "happy", "curious": "thinking", "excited": "excited",
	"surprised": "surprised", "gently_concerned": "worried", "sad": "sad", "happy": "happy",
}
const DEFAULT_STYLE: String = "neutral"
## Speaking time when there is no voice to time it: per character and per word (the owner's narrator rule).
const SECONDS_PER_CHARACTER: float = 0.055
const SECONDS_PER_WORD: float = 0.025
const MARK: String = "*"
const TRAILING_PUNCTUATION: String = ",.;:!?\"')"
static var _voice_word: RegEx = RegEx.create_from_string(r"(*UCP)\S+")


static var _reply_fence := RegEx.create_from_string(r"^ {0,3}(\x60{3,}|~{3,})(.*)$")
static var _reply_heading := RegEx.create_from_string(r"^ {0,3}#{1,6}[ \t]+(.+?)(?:[ \t]+#+[ \t]*)?$")
static var _reply_list := RegEx.create_from_string(r"^ {0,3}(?!(?:-[ \t]*){3,}$|\*(?:[ \t]*\*){2,}[ \t]*$)(?:[-+*]|\d{1,9}[.)])[ \t]+")
static var _reply_code := RegEx.create_from_string(r"(?<![\\\x60])(\x60+)([^\x60\r\n]+)\1(?!\x60)")
static var _reply_link := RegEx.create_from_string(r"(?<![!\\])\[([^\[\]\r\n]+)\]\((?:[^\s()]|\([^\s()]*\))+\)")
static var _reply_bold := RegEx.create_from_string(r"(?<![\\\w*_])(\*\*|__)(?=\S)(.+?\S|\S)\1(?![\w*_])")
static var _reply_italic := RegEx.create_from_string(r"(?<![\\\w*_])([*_])(?![*_]|\s)(.+?\S|\S)\1(?![\w*_])")


class Word:
	## Where the word sits in its sentence's text.
	var at: int
	var length: int
	## Mouth shapes for the word at their own pace; scaled to the word's time when spoken.
	var beats: Array[MsWaterSpeech.Beat]

	func _init(p_at: int, p_length: int, p_beats: Array[MsWaterSpeech.Beat]) -> void:
		at = p_at
		length = p_length
		beats = p_beats


class Sentence:
	var style: String
	## Its place in the call (1 for the first sentence of the call's first speech), for the caption; 0 until a call numbers it.
	var number: int = 0
	## Without the marks, with runs of spaces made one: the text the voice is sent.
	var text: String
	## One flag per character of `text`: 1 where it is highlighted.
	var marked: PackedByteArray
	var words: Array[Word] = []


## When a sentence is spoken, in seconds from the start of the speech: the sentence, and each word.
class Timing:
	var start: float
	var end: float
	## One (start, end) per word of the sentence.
	var words: PackedVector2Array = []


## Author-supplied trim for one spoken clip, in decibels.
static func valid_gain(value: Variant) -> bool:
	if value is not float and value is not int: return false
	var db: float = value
	return is_finite(db) and absf(db) <= 24.0


## The voice's styles, in the table's order.
static func styles() -> PackedStringArray:
	return PackedStringArray(EMOTION_OF_STYLE.keys())


## A sentence from its style (one of styles(); the caller checks it) and its marked text, or null
## with what is wrong with the text in `problem`.
static func sentence(style: String, marked_text: String, problem: Array[String]) -> Sentence:
	var out: Sentence = Sentence.new()
	out.style = style
	var highlighting: bool = false
	var pending_space: bool = false
	## Whether highlighting was on when the pending space was read.
	var space_in_highlight: bool = false
	for character: String in marked_text:
		if character == MARK:
			highlighting = not highlighting
			continue
		if character == " " or character == "\t" or character == "\n" or character == "\r":
			pending_space = not out.text.is_empty()
			space_in_highlight = highlighting
			continue
		if pending_space:
			# A space inside a highlight is highlighted too, so a marked phrase reads as one; the
			# space between two highlights side by side is not.
			out.text += " "
			out.marked.append(1 if space_in_highlight and highlighting else 0)
			pending_space = false
		out.text += character
		out.marked.append(1 if highlighting else 0)
	if highlighting:
		problem.append("a *highlight* needs a closing *")
		return null
	if out.text.is_empty():
		problem.append("a sentence needs some text")
		return null
	var at: int = 0
	for token: String in out.text.split(" "):
		# The shapes of the word itself: a pause for its punctuation would close her mouth inside the word's own time.
		out.words.append(Word.new(at, token.length(), MsWaterSpeech.beats(token.rstrip(TRAILING_PUNCTUATION))))
		at += token.length() + 1
	return out


## The bubble and synthesizer share this text so formatting never changes their word offsets.
static func readable_answer(answer: String) -> String:
	var lines := answer.split("\n")
	var fence := ""
	for index: int in lines.size():
		var line := lines[index]
		var delimiter := _reply_fence.search(line)
		if delimiter != null:
			var marks := delimiter.get_string(1)
			if fence.is_empty():
				fence = marks
			elif marks.begins_with(fence) and delimiter.get_string(2).strip_edges().is_empty():
				fence = ""
			continue
		if not fence.is_empty():
			continue
		var heading := _reply_heading.search(line)
		line = heading.get_string(1) if heading != null else _reply_list.sub(line, "")
		var parts: PackedStringArray = []
		var offset := 0
		for code: RegExMatch in _reply_code.search_all(line):
			parts.append(_readable_prose(line.substr(offset, code.get_start() - offset)))
			parts.append(code.get_string(2))
			offset = code.get_end()
		parts.append(_readable_prose(line.substr(offset)))
		lines[index] = "".join(parts)
	return "\n".join(lines)


static func _readable_prose(text: String) -> String:
	var words := _reply_link.sub(text, "$1", true)
	words = _reply_bold.sub(words, "$2", true)
	return _reply_italic.sub(words, "$2", true)


## Chat answers retain their punctuation, spacing and newlines. The voice counts whole words,
## so pronunciation substitutions with the same word count keep these written offsets.
static func verbatim(text: String) -> Sentence:
	var line := Sentence.new()
	line.text = text
	for token: RegExMatch in _voice_word.search_all(text):
		var written := token.get_string()
		line.words.append(Word.new(token.get_start(), written.length(),
			MsWaterSpeech.beats(written.rstrip(TRAILING_PUNCTUATION))))
	return line


## The service may segment one reply into several cues. Match by word position, as with
## an authored cue, then use the same typing and mouth progression as Chalkatoon.
static func answer_timing(line: Sentence, timings: Dictionary, seconds: float) -> Timing:
	var words: Array = []
	for cue: Dictionary in timings.get("cues", []):
		var cue_words: Array = cue.get("words", [])
		words.append_array(cue_words)
	var notes: Array[String] = []
	var stitched := {"duration_ms": seconds * 1000.0, "words_available": not words.is_empty(),
		"cues": [{"start_ms": 0.0, "end_ms": seconds * 1000.0, "words": words}]}
	return from_voice([line], stitched, notes)[0]


## The playing part of MsWaterSpeaker uses the word at the current sound position.
static func speaking_mouth(line: Sentence, timing: Timing, at: float) -> StringName:
	for index: int in line.words.size():
		var window: Vector2 = timing.words[index]
		if at >= window.x and at < window.y:
			return mouth_at(line.words[index], at - window.x, window.y - window.x)
	return &"rest"


## The voice request for these sentences: [{style, text}]. A style in `avoid` is asked for as the neutral one.
static func request(sentences: Array[Sentence], avoid: PackedStringArray, pronunciation: MsWaterSayAs = null,
		neutral_voice: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for line: Sentence in sentences:
		out.append({"style": DEFAULT_STYLE if neutral_voice or line.style in avoid else line.style,
			"text": line.text if pronunciation == null else pronunciation.spoken(line.text)})
	return out


static func word_count(sentences: Array[Sentence]) -> int:
	var count: int = 0
	for line: Sentence in sentences:
		count += voice_word_count(line.text)
	return count


static func voice_word_count(text: String) -> int:
	return _voice_word.search_all(text).size()


## Times for speaking without a voice: each sentence straight after the one before, by the narrator rule.
static func estimate(sentences: Array[Sentence]) -> Array[Timing]:
	var out: Array[Timing] = []
	var clock: float = 0.0
	for line: Sentence in sentences:
		var seconds: float = _narrated_seconds(line)
		out.append(_spread(line, clock, clock + seconds))
		clock += seconds
	return out


## Times from voice-service's timings ({duration_ms, words_available, cues: [{start_ms, end_ms,
## words: [{w, s, e}]}]}, whole ms). A cue without its words has them spread over the cue by the
## narrator rule; timings that do not have one cue per sentence are replaced by the estimate,
## stretched over the audio, and a note says so.
static func from_voice(sentences: Array[Sentence], timings: Dictionary, notes: Array[String]) -> Array[Timing]:
	var cues: Array = timings.get("cues", [])
	if cues.size() != sentences.size():
		notes.append("the voice timed %d sentences, not %d; word times are estimated" % [cues.size(), sentences.size()])
		var estimated: Array[Timing] = estimate(sentences)
		var stretch: float = JsonNumbers.number(timings.get("duration_ms"), 0.0) / 1000.0 / maxf(estimated[-1].end, 0.001)
		var stretched: Array[Timing] = []
		for timing: Timing in estimated:
			stretched.append(_spread(sentences[stretched.size()], timing.start * stretch, timing.end * stretch))
		return stretched
	var out: Array[Timing] = []
	var words_available: bool = true if timings.get("words_available") else false
	for index: int in sentences.size():
		var cue: Dictionary = cues[index]
		var line: Sentence = sentences[index]
		var words: Array = cue.get("words", [])
		if not words_available or words.size() != line.words.size():
			notes.append("the voice timed %d of sentence %d's %d words; their times are estimated" % [
					words.size() if words_available else 0, index + 1, line.words.size()])
			out.append(_spread(line, JsonNumbers.number(cue["start_ms"], 0.0) / 1000.0, JsonNumbers.number(cue["end_ms"], 0.0) / 1000.0))
			continue
		var timing: Timing = Timing.new()
		timing.start = JsonNumbers.number(cue["start_ms"], 0.0) / 1000.0
		timing.end = JsonNumbers.number(cue["end_ms"], 0.0) / 1000.0
		for word: Dictionary in words:
			timing.words.append(Vector2(JsonNumbers.number(word["s"], 0.0) / 1000.0, JsonNumbers.number(word["e"], 0.0) / 1000.0))
		out.append(timing)
	return out


## The mouth shape for a word `into` seconds after it starts, `seconds` long: its beats, scaled to fit.
static func mouth_at(word: Word, into: float, seconds: float) -> StringName:
	var total: float = 0.0
	for beat: MsWaterSpeech.Beat in word.beats:
		total += beat.seconds
	var at: float = clampf(into / maxf(seconds, 0.001), 0.0, 1.0) * total
	for beat: MsWaterSpeech.Beat in word.beats:
		at -= beat.seconds
		if at < 0.0:
			return beat.shape
	return &"rest"


## How many characters of the sentence are showing at `clock`: whole words once begun are typed
## out through their own time, letter by letter.
static func typed(line: Sentence, timing: Timing, clock: float) -> int:
	var shown: int = 0
	for index: int in line.words.size():
		var window: Vector2 = timing.words[index]
		if clock < window.x:
			break
		var word: Word = line.words[index]
		var fraction: float = 1.0 if window.y <= window.x else clampf((clock - window.x) / (window.y - window.x), 0.0, 1.0)
		shown = word.at + ceili(fraction * word.length)
	return shown


## How long a sentence takes by the narrator rule.
static func _narrated_seconds(line: Sentence) -> float:
	return SECONDS_PER_CHARACTER * line.text.length() + SECONDS_PER_WORD * line.words.size()


## Words spread over [start, end] in proportion to the narrator rule: each word its characters and
## its share, each space between words a character's time.
static func _spread(line: Sentence, start: float, end: float) -> Timing:
	var timing: Timing = Timing.new()
	timing.start = start
	timing.end = end
	var scale: float = (end - start) / _narrated_seconds(line)
	var clock: float = start
	for word: Word in line.words:
		var seconds: float = (SECONDS_PER_CHARACTER * word.length + SECONDS_PER_WORD) * scale
		timing.words.append(Vector2(clock, clock + seconds))
		clock += seconds + SECONDS_PER_CHARACTER * scale
	return timing
