extends RefCounted
## TEST SUPPORT (s2 voice): a stand-in for HexyConfig (scripts/core/config.gd,
## not ported), handed to Qwen.config by a test. Starts at the frozen defaults
## (qwen.max_tokens 80, qwen.one_line_only true, qwen.max_sentences 1);
## set_value() overrides one key, as the frozen tests did on the real config.

var _values: Dictionary = {
	"qwen.max_tokens": 80,
	"qwen.one_line_only": true,
	"qwen.max_sentences": 1,
}


func get_value(key: String) -> Variant:
	return _values.get(key)


func set_value(key: String, value: Variant) -> void:
	_values[key] = value
