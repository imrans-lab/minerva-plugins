extends RefCounted

class MsWaterSayAs extends RefCounted:
	## Apply pronunciation rules to synthesis text at word boundaries.

	static var _word: RegEx = RegEx.create_from_string(r"(*UCP)\w+(?:[-'’]\w+)*")
	static var _space: RegEx = RegEx.create_from_string(r"(*UCP)\s")

	var problem: String = ""
	var _respellings: Dictionary[String, String] = {}
	var _pattern: RegEx


	static func read(value: Variant, names: bool = false) -> MsWaterSayAs:
		var policy: MsWaterSayAs = MsWaterSayAs.new()
		if not value is Array:
			policy.problem = "say_as needs a list of words and respellings"
			return policy
		for item: Variant in value:
			var pair: Dictionary = item if item is Dictionary else {}
			var word_value: Variant = pair.get("word")
			var respelling_value: Variant = pair.get("respelling")
			var word: String = word_value if word_value is String else ""
			var respelling: String = respelling_value if respelling_value is String else ""
			var match_word: RegExMatch = _word.search(word)
			var valid: bool = valid_name_pair(word, respelling) if names else (
					match_word != null and match_word.get_string() == word and not respelling.is_empty() and _space.search(respelling) == null)
			if pair.size() != 2 or not valid:
				policy.problem = "Use whole words and the same number of words in both fields." if names else "say_as needs one whole written word and one respelled word per entry"
				return policy
			var key: String = word.to_lower()
			if policy._respellings.has(key):
				policy.problem = "say_as repeats a written word ignoring case"
				return policy
			policy._respellings[key] = respelling
		return policy


	static func valid_name_pair(word: String, respelling: String) -> bool:
		var parts: PackedStringArray = word.split(" ")
		var sounds: PackedStringArray = respelling.split(" ")
		if parts.size() != sounds.size() or word.length() > 80 or respelling.length() > 80:
			return false
		for index: int in parts.size():
			var written: RegExMatch = _word.search(parts[index])
			var spoken_word: RegExMatch = _word.search(sounds[index])
			if written == null or written.get_string() != parts[index] or spoken_word == null or spoken_word.get_string() != sounds[index]:
				return false
		return true


	## Later layers win for the same written name. Substitutions never feed back into the rules.
	static func combine(layers: Array[MsWaterSayAs]) -> MsWaterSayAs:
		var result: MsWaterSayAs = MsWaterSayAs.new()
		for layer: MsWaterSayAs in layers:
			if layer != null and layer.problem.is_empty():
				result._respellings.merge(layer._respellings, true)
		return result


	func spoken(text: String) -> String:
		if _respellings.is_empty() or not problem.is_empty(): return text
		if _pattern == null:
			var keys: Array = _respellings.keys()
			keys.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
			# The written names were validated as words and spaces.
			_pattern = RegEx.create_from_string(r"(*UCP)(?i)(?<!\w)(?<!\w[-'’])(?:" + "|".join(keys) + r")(?!\w|[-'’]\w)")
		var parts: PackedStringArray = []
		var start: int = 0
		for found: RegExMatch in _pattern.search_all(text):
			parts.append(text.substr(start, found.get_start() - start))
			var replacement: String = _respellings.get(found.get_string().to_lower(), found.get_string())
			parts.append(replacement)
			start = found.get_end()
		if parts.is_empty(): return text
		parts.append(text.substr(start))
		return "".join(parts)
