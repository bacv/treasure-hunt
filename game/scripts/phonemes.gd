class_name Phonemes
extends RefCounted

const ONES := ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
const TENS := ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
const SIGNS := {"&": "and", "%": "percent", "+": "plus", "=": "equals", "@": "at", "#": "number", "$": "dollars", "€": "euros"}
const SHORT := {"lol": "ˈɛl ˌO ˈɛl", "vis": "vˈɪs", "ok": "ˌOkˈA", "pls": "plˈiz", "plz": "plˈiz", "thx": "θˈæŋks", "u": "jˈu", "ur": "jˈʊɹ", "mcp": "ˌɛmsˌipˈi", "im": "ˌIm", "dont": "dˈOnt", "cant": "kˈænt", "lets": "lˈɛts", "haha": "hɑhˈɑ"}
const LETTERS := {"a": "ˈA", "b": "bˈi", "c": "sˈi", "d": "dˈi", "e": "ˈi", "f": "ˈɛf", "g": "ʤˈi", "h": "ˈAʧ", "i": "ˈI", "j": "ʤˈA", "k": "kˈA", "l": "ˈɛl", "m": "ˈɛm", "n": "ˈɛn", "o": "ˈO", "p": "pˈi", "q": "kjˈu", "r": "ˈɑɹ", "s": "ˈɛs", "t": "tˈi", "u": "jˈu", "v": "vˈi", "w": "dˈʌbᵊlju", "x": "ˈɛks", "y": "wˈI", "z": "zˈi"}
const ACCENTS := {"ą": "a", "č": "ch", "ę": "e", "ė": "eh", "į": "ee", "š": "sh", "ų": "oo", "ū": "oo", "ž": "zh", "ä": "e", "ö": "o", "ü": "oo", "ß": "ss", "é": "ay", "è": "e", "ê": "e", "ë": "e", "á": "a", "à": "a", "â": "a", "ã": "a", "å": "o", "ç": "s", "í": "ee", "î": "ee", "ï": "ee", "ó": "o", "ô": "o", "ò": "o", "õ": "o", "ø": "o", "ú": "oo", "ù": "oo", "û": "oo", "ñ": "ny", "ł": "w", "ń": "n", "ś": "sh", "ć": "ch", "ź": "zh", "ż": "zh", "ř": "rzh", "ý": "ee", "ě": "ye", "ď": "d", "ť": "t", "ň": "ny", "æ": "a"}
const SOUNDS := [["tion", "ʃᵊn"], ["igh", "I"], ["tch", "ʧ"], ["sch", "ʃ"], ["eau", "O"], ["sh", "ʃ"], ["ch", "ʧ"], ["th", "θ"], ["ph", "f"], ["wh", "w"], ["ck", "k"], ["ng", "ŋ"], ["qu", "kw"], ["zh", "ʒ"], ["kn", "n"], ["wr", "ɹ"],
	["ee", "i"], ["ea", "i"], ["ie", "i"], ["oo", "u"], ["ai", "A"], ["ay", "A"], ["ei", "A"], ["ey", "A"], ["oa", "O"], ["ou", "W"], ["ow", "W"], ["oi", "Y"], ["oy", "Y"], ["au", "ɔ"], ["aw", "ɔ"], ["ew", "u"], ["er", "ɜɹ"], ["ir", "ɜɹ"], ["ur", "ɜɹ"], ["ar", "ɑɹ"], ["or", "ɔɹ"],
	["a", "æ"], ["b", "b"], ["d", "d"], ["e", "ɛ"], ["f", "f"], ["g", "ɡ"], ["h", "h"], ["i", "ɪ"], ["j", "ʤ"], ["k", "k"], ["l", "l"], ["m", "m"], ["n", "n"], ["o", "ɑ"], ["p", "p"], ["q", "k"], ["r", "ɹ"], ["s", "s"], ["t", "t"], ["u", "ʌ"], ["v", "v"], ["w", "w"], ["x", "ks"], ["z", "z"]]
const LONG := {"a": "A", "e": "i", "i": "I", "o": "O", "u": "u"}
const VOWELS := "aeiouy"
const VOICED := "AIOWYiuæɛɪɑʌɔɜ"
const PAUSES := ".,!?;:"

static var book := PackedStringArray()


static func read(path: String) -> bool:
	book = FileAccess.get_file_as_string(path).split("\n", false)
	return not book.is_empty()


static func look_up(word: String) -> String:
	var key := word + " "
	var i := book.bsearch(key)
	return book[i].substr(key.length()) if i < book.size() and book[i].begins_with(key) else ""


static func number(n: int) -> String:
	if n < 20:
		return ONES[n]
	if n < 100:
		return TENS[n / 10] + ("" if n % 10 == 0 else " " + ONES[n % 10])
	if n < 1000:
		return ONES[n / 100] + " hundred" + ("" if n % 100 == 0 else " " + number(n % 100))
	return number(n / 1000) + " thousand" + ("" if n % 1000 == 0 else " " + number(n % 1000))


static func digits(text: String) -> String:
	if text.length() <= 6 and not (text.length() > 1 and text[0] == "0"):
		return number(int(text))
	var out: PackedStringArray = []
	for one in text:
		out.append(ONES[int(one)])
	return " ".join(out)


static func spell(word: String) -> String:
	var out: PackedStringArray = []
	for one in word:
		if LETTERS.has(one):
			out.append(LETTERS[one])
	return " ".join(out)


static func guess(word: String) -> String:
	word = word.replace("'", "")
	if not Array(word.split("")).any(func(c: String) -> bool: return c in VOWELS):
		return spell(word)
	var out := ""
	var i := 0
	while i < word.length():
		var one := word[i]
		var after := word[i + 1] if i + 1 < word.length() else ""
		if after == one and not one in VOWELS:
			i += 1
			continue
		if one in "aiou" and i == word.length() - 3 and word[-1] == "e" and not word[-2] in "aeiouywx":
			out += LONG[one] + guess_one(word[-2], "e")
			break
		if one == "e" and i == word.length() - 1 and i > 2:
			break
		if one in "aeiou" and i == word.length() - 1:
			out += {"a": "ə", "e": "i", "i": "i", "o": "O", "u": "u"}[one]
			break
		var found := false
		for pair: Array in SOUNDS:
			if pair[0].length() > 1 and word.substr(i, pair[0].length()) == pair[0]:
				out += pair[1]
				i += pair[0].length()
				found = true
				break
		if found:
			continue
		out += ("j" if i == 0 else "i") if one == "y" else guess_one(one, after)
		i += 1
	for at in out.length():
		if out[at] in VOICED:
			return out.insert(at, "ˈ")
	return out


static func guess_one(one: String, after: String) -> String:
	if one == "c":
		return "s" if after != "" and after in "eiy" else "k"
	for pair: Array in SOUNDS:
		if pair[0] == one:
			return pair[1]
	return ""


static func sound(word: String) -> String:
	if SHORT.has(word):
		return SHORT[word]
	var known := look_up(word)
	if known:
		return known
	if word.ends_with("'s"):
		return sound(word.left(-2)) + "z"
	return guess(word)


static func of(text: String) -> String:
	var plain := ""
	for one in text.to_lower().replace("’", "'"):
		plain += ACCENTS.get(one, " %s " % SIGNS[one] if SIGNS.has(one) else one)
	var out := ""
	var i := 0
	while i < plain.length():
		var one := plain[i]
		var j := i + 1
		if one >= "0" and one <= "9":
			while j < plain.length() and plain[j] >= "0" and plain[j] <= "9":
				j += 1
			for word in digits(plain.substr(i, j - i)).split(" "):
				out = gap(out) + sound(word)
		elif one >= "a" and one <= "z":
			while j < plain.length() and (plain[j] >= "a" and plain[j] <= "z" or plain[j] == "'"):
				j += 1
			var word := plain.substr(i, j - i).trim_suffix("'")
			if word.length() <= 40:
				out = gap(out) + sound(word)
		elif one in PAUSES and out and not out[-1] in PAUSES:
			out += one
		i = j
	return out.left(480)


static func gap(text: String) -> String:
	return text + " " if text else ""
