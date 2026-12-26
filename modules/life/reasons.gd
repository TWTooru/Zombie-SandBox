class_name Reasons
extends RefCounted

## Turns what tipped a decision into plain words: the biggest pushes first, three at most.

const MOST: int = 3


## `terms` maps a reason to how hard it pushed; `facts` fill in the words.
static func explain(terms: Dictionary, facts: Dictionary) -> PackedStringArray:
	var keys: Array = terms.keys().filter(func(key: String) -> bool: return float(terms[key]) > 0.0)
	keys.sort_custom(func(a: String, b: String) -> bool:
		return a < b if terms[a] == terms[b] else float(terms[a]) > float(terms[b]))
	var out := PackedStringArray()
	for key: String in keys:
		var text: String = _words(key, facts)
		if not text.is_empty() and out.size() < MOST:
			out.append(text)
	return out


## A building name followed by more Chinese needs a space after a number: 民宅 07 的頭目.
static func spaced(name: String) -> String:
	return name + " " if not name.is_empty() and name[name.length() - 1].is_valid_int() else name


## Empty when the thing is too ordinary to be worth saying.
static func _words(key: String, facts: Dictionary) -> String:
	match key:
		"lack":
			var days: float = facts.get("days", 0.0)
			return "家裡只剩 %d 天的糧" % int(days) if days >= 1.0 else "家裡快沒糧了"
		"hunger":
			var hunger: float = facts.get("hunger", 0.0)
			return "餓了 %d 天" % int(hunger) if hunger >= 1.0 else ""
		"household_hunger":
			return "大家在挨餓"
		"nerve":
			return "膽子大" if float(facts.get("nerve", 0.0)) >= 0.6 else ""
		"trust":
			return "信得過別人" if float(facts.get("trust", 0.0)) >= 0.6 else ""
		"fitness":
			return "身體好" if float(facts.get("fitness", 0.0)) >= 0.6 else ""
		"skill":
			return "手巧" if float(facts.get("skill", 0.0)) >= 0.6 else ""
		"low_conscience":
			return "良心低" if float(facts.get("conscience", 1.0)) < 0.4 else ""
		"grievance":
			return "受不了頭目"
		"grudge":
			return "和%s有仇" % spaced(facts.get("enemy", ""))
		"called":
			return "頭目叫他去"
		"duty":
			return "農場缺人手"
		"breached":
			return "家門破了"
		"damaged":
			return "家門壞了"
		"wounded":
			return "受了傷"
		"weak":
			return "餓得沒力氣"
		"homeless":
			return "沒有家"
		"idle":
			return "沒什麼要緊事"
	return ""
