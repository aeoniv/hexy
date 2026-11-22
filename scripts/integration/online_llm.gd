extends Node
## THE OPTIONAL ONLINE MODEL (b184 d, owner "Build all 4"): the user's OWN Gemini API key,
## pasted in chat ("gemini key ..."), kept only on this phone: in the ANDROID KEYSTORE through
## IxBody (ixbody/8 secret_put/get/clear: AES-256-GCM, the key generated in AndroidKeyStore).
## With no such plugin (the desktop, a test) a vault stand-in or the old file
## (user://secrets/gemini.bin, encrypted with the device id) holds it; on a phone with the
## plugin an old file is moved into the keystore and deleted.
## Off by default; "gemini on" / "gemini off" / "gemini forget". The key is never printed,
## logged, said in chat or sent anywhere but Google's generateContent endpoint.

signal answered(text: String)

const DEFAULT_PATH: String = "user://secrets/gemini.bin"
const URL: String = "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent"
const TIMEOUT_S: float = 8.0

var path: String = DEFAULT_PATH
var enabled: bool = false
var _key: String = ""
## A test's stand-in for the network: func(body: String, key: String, done: Callable) -> void,
## done.call(ok: bool, text: String).
var transport: Callable = Callable()
var _http: HTTPRequest = null


const ALIAS: String = "gemini"
const VAULT_NEEDS: String = "ixbody/8"
## The keystore: an object with secret_put(alias, value) / secret_get(alias) / secret_clear(alias),
## or null (the file). A test hands a stand-in.
var vault: Object = null


func _init(p_path: String = DEFAULT_PATH, p_vault: Object = null) -> void:
	path = p_path
	vault = p_vault if p_vault != null else _plugin_vault()
	_load()


static func _plugin_vault() -> Object:
	if not Engine.has_singleton("IxBody"):
		return null
	var s: Object = Engine.get_singleton("IxBody")
	return s if s != null and String(s.call("plugin_version")) == VAULT_NEEDS else null


func _load() -> void:
	if vault != null:
		_load_file()
		if _key != "":
			# migrate the old file into the keystore, then delete it
			_save()
			DirAccess.remove_absolute(path)
			print("hexy proof: gemini_key_migrated")
			return
		var v: Variant = JSON.parse_string(String(vault.call("secret_get", ALIAS)))
		if v is Dictionary:
			_key = String((v as Dictionary).get("key", ""))
			enabled = bool((v as Dictionary).get("on", false)) and _key != ""
		return
	_load_file()


func _pass() -> String:
	return "hexy-" + OS.get_unique_id()


func _load_file() -> void:
	if not FileAccess.file_exists(path):
		return
	var f: FileAccess = FileAccess.open_encrypted_with_pass(path, FileAccess.READ, _pass())
	if f == null:
		return
	var v: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if v is Dictionary:
		_key = String((v as Dictionary).get("key", ""))
		enabled = bool((v as Dictionary).get("on", false)) and _key != ""


func _save() -> void:
	if vault != null:
		vault.call("secret_put", ALIAS, JSON.stringify({"key": _key, "on": enabled}))
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open_encrypted_with_pass(path, FileAccess.WRITE, _pass())
	if f != null:
		f.store_string(JSON.stringify({"key": _key, "on": enabled}))
		f.close()


func has_key() -> bool:
	return _key != ""


## A key looks like one: letters, digits, - and _, 20..80 long.
static func key_ok(k: String) -> bool:
	if k.length() < 20 or k.length() > 80:
		return false
	for ch in k:
		if not (ch.is_valid_identifier() or (ch >= "0" and ch <= "9") or ch == "-"):
			return false
	return true


func set_key(k: String) -> bool:
	k = k.strip_edges()
	if not key_ok(k):
		return false
	_key = k
	enabled = true
	_save()
	return true


func set_on(on: bool) -> void:
	enabled = on and _key != ""
	_save()


func forget() -> void:
	_key = ""
	enabled = false
	if vault != null:
		vault.call("secret_clear", ALIAS)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func live() -> bool:
	return enabled and _key != ""


## Ask once; done.call(ok, text). Never prints the key.
func ask(prompt: String, done: Callable) -> void:
	if not live():
		done.call(false, "")
		return
	var body: String = JSON.stringify({"contents": [{"parts": [{"text": prompt}]}],
		"generationConfig": {"maxOutputTokens": 80, "temperature": 0.4}})
	if transport.is_valid():
		transport.call(body, _key, done)
		return
	if _http == null:
		_http = HTTPRequest.new()
		_http.timeout = TIMEOUT_S
		add_child(_http)
	if _http.get_http_client_status() != HTTPClient.STATUS_DISCONNECTED:
		done.call(false, "")
		return
	_http.request_completed.connect(func(res: int, code: int, _h: PackedStringArray, b: PackedByteArray) -> void:
		done.call(res == HTTPRequest.RESULT_SUCCESS and code == 200, text_of(b.get_string_from_utf8())), CONNECT_ONE_SHOT)
	if _http.request(URL, ["Content-Type: application/json", "x-goog-api-key: " + _key], HTTPClient.METHOD_POST, body) != OK:
		done.call(false, "")


## The first candidate's text of a generateContent reply, "" none.
static func text_of(json: String) -> String:
	var v: Variant = JSON.parse_string(json)
	if not (v is Dictionary):
		return ""
	var c: Variant = (v as Dictionary).get("candidates")
	if not (c is Array) or (c as Array).is_empty():
		return ""
	var parts: Variant = ((c as Array)[0] as Dictionary).get("content", {}).get("parts")
	if not (parts is Array) or (parts as Array).is_empty():
		return ""
	return String(((parts as Array)[0] as Dictionary).get("text", "")).strip_edges()
