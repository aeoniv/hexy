class_name Consents
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")

## THE CONSENT STORE. Ported from ix64-hexy's Phase 9.7.
##
## A stored answer PERSISTS: a consent switched off must stay off across a
## restart, and a stored `true` buys nothing on its own — every sensor this
## file gates still asks its own OS permission dialog and its own runtime
## gate before it opens anything.
##
## WHAT IS IN THE FILE, EXHAUSTIVELY: one boolean per switch in KEYS and,
## under ASKED, the Android permissions the shell's Allow all has asked for
## (build-order step B3). No timestamps, no device id, no history of
## switching. `user://consents.json`, plain JSON, rewritten whole on every
## change.
##
## (B3) ALLOW ALL WRITES HERE. One tap on Allow all saves every switch on
## (consents default on: the first prototype's owner ruled that stopping to
## toggle things off is very annoying) and records which permissions its one
## OS request covered, so a later launch resumes the senses with no tap and
## the card does not come back for those permissions. From GDScript a
## permission never asked, denied and blocked look alike, and what Android did
## before this record existed is not knowable here: the record says only
## whether THIS app's Allow all tap is known. With none, a permission not
## granted reads "unknown" (the card on 01); after the tap, "asked and not
## granted" (denied: open Settings, on 02 and 08).
##
## IT NEVER CROSSES THE WIRE. Nothing in this file, and nothing that reads
## it, may put a consent on a signal, a mesh event or a socket.
##
## PURE AND STATIC, so the whole of it is drivable in a test with `use_path`
## and no scene tree, no node and no app.
##
## PERSISTENCE NOTE — this writes synchronously on every [method remember]
## rather than debouncing like [HexyConfig] does (see `scripts/core/config.gd`
## for that pattern). A consent toggle is a deliberate, rare tap — not a
## slider dragged across its range — so there is no burst of writes to
## collapse, and a debounce would only add a window where a crash right after
## toggling a switch to OFF could lose exactly the answer this file exists to
## keep. [Broker] (`scripts/core/broker.gd`), whose state can change several
## times a second, uses the debounced pattern instead.

## The switches. The strings are the file's keys and the app's names for
## them, deliberately the same: a rename that changed one and not the other
## would silently forget a person's NO. VOICE is the microphone, BODY motion
## and the compass, PLACE coarse place (B3; the ixloc adapter's gate).
const VOICE := Spine.SENSES.sound.consent
const VISION := Spine.SENSES.sight.consent
const BODY := Spine.SENSES.body.consent
const AGENT := Spine.SENSES.people.consent
const PLACE := Spine.SENSES.place.consent
const KEYS := [VOICE, VISION, BODY, AGENT, PLACE]
## The file's one list: the permissions Allow all asked for (full Android names).
const ASKED := "asked"

const PATH := "user://consents.json"

## Overridable so a test writes into its own file and never touches the
## profile of whoever is running the suite. Static, like everything else here.
static var _path := PATH

## THE DURABLE JSON STORE, HANDED IN (port s3 senses). The frozen source
## preloaded scripts/core/safe_write.gd; that file is the journal's, and senses
## may load nothing outside itself, so the shell hands it in (see
## scripts/integration/hand_ins.gd). Duck-typed: `read_json(path) -> {ok,
## value}` and `write_json(path, data) -> bool`, SafeWrite's two statics.
##
## WITH NOTHING HANDED IN, NOTHING IS REMEMBERED: every switch reads as never
## asked (so [method resolve] answers the caller's default, and the senses
## default every gate to off) and [method remember] writes nothing and returns
## false. The frozen desktop persisted to user://consents.json; this build
## does too once the journal's store is wired, and until then says it cannot.
static var store: Object = null


## Named use_path, not set_path: on a class, Consents.set_path(...) resolves to
## Resource.set_path of the script itself and this function is never called.
static func use_path(p: String) -> void:
	_path = p if p != "" else PATH


static func path() -> String:
	return _path


## Everything on disk, as {key: bool}. An unreadable, absent or corrupt file is
## an EMPTY dictionary and never an error: a profile that failed to parse must
## fall back to the defaults, not to a crash on the first frame of the app.
static func load_all() -> Dictionary:
	var parsed: Dictionary = _read_doc()
	var out := {}
	for k: Variant in (parsed as Dictionary):
		var key := String(k)
		if not KEYS.has(key):
			# A key this build does not know is DROPPED rather than carried.
			continue
		out[key] = bool((parsed as Dictionary)[k])
	return out


## The whole file as it is on disk ({} when absent, unreadable or not an object).
static func _read_doc() -> Dictionary:
	if store == null:
		return {}
	var loaded: Dictionary = store.call("read_json", _path)
	if not bool(loaded.get("ok", false)):
		return {}
	var parsed: Variant = loaded["value"]
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


## (B3) The permissions Allow all has asked for, ever, on this install.
static func asked() -> PackedStringArray:
	var out := PackedStringArray()
	var list: Variant = _read_doc().get(ASKED)
	if list is Array:
		for p: Variant in list:
			if p is String and not out.has(String(p)):
				out.append(String(p))
	return out


## (B3) Allow all's one request covered `perms`: added to the record. True when
## the file was written.
static func remember_asked(perms: PackedStringArray) -> bool:
	if store == null:
		print("consents: no store handed in, nothing remembered for ", ASKED)
		return false
	var have := asked()
	for p in perms:
		if not have.has(p):
			have.append(p)
	return _write(load_all(), have)


static func _write(switches: Dictionary, asked_list: PackedStringArray) -> bool:
	var doc: Dictionary = switches.duplicate()
	if not asked_list.is_empty():
		doc[ASKED] = Array(asked_list)
	if not bool(store.call("write_json", _path, doc)):
		print("consents: could not write ", _path)
		return false
	return true


## What was saved for one switch, or `null` when nothing ever was. `null` and
## not `false`, because "never asked" and "said no" are different answers.
static func saved(key: String) -> Variant:
	var all := load_all()
	if not all.has(key):
		return null
	return bool(all[key])


## THE ONE READ THE APP MAKES. The saved answer if there is one, the build's
## default if there is not.
static func resolve(key: String, fallback: bool) -> bool:
	var s: Variant = saved(key)
	if s == null:
		return fallback
	return bool(s)


## THE ONE WRITE. Called from the seams that already own each switch, on every
## change and only on a change. Returns whether the file was actually written.
static func remember(key: String, on: bool) -> bool:
	if not KEYS.has(key):
		return false
	if store == null:
		print("consents: no store handed in, nothing remembered for ", key)
		return false
	var all := load_all()
	all[key] = on
	return _write(all, asked())


## Forget everything. Not wired to any button — it exists so a test can start
## from a phone that has never been consented on.
static func clear() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		var abs_path := ProjectSettings.globalize_path("%s%s" % [_path, suffix])
		if FileAccess.file_exists(abs_path):
			DirAccess.remove_absolute(abs_path)
