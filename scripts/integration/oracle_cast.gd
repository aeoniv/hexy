extends RefCounted
## THE CAST — six lines drawn with a thumb on the character, signed, and kept.
##
## Build plan step 2, "Cast — classic". The oracle surface has ONE tap target
## for a reading and it is the creature in the middle of the glass. Six taps
## draw six lines from the ground up, and what the sixth one finishes is not a
## picture: it is a CastRecord, signed with this phone's one key and appended to
## the tangle as a receipt, so the figure a person threw on a Tuesday is still
## the figure they threw when the phone comes back from flat.
##
## ── WHY THIS FILE HAS NO NODES IN IT ────────────────────────────────────────
##
## The same bargain `oracle_surface.layout()` struck and `ledger.gd` was built
## under: everything here is arithmetic over integers and dictionaries, so
## `tests/cast_smoke.gd` drives a whole cast — a long press, a double tap, a
## timeout, a signature and a reboot — with no window, no phone and no clock but
## the one the caller passes in. `oracle_surface.gd` owns the touch target and
## the six rows of pixels; this file owns what a tap MEANS.
##
## ── THREE COINS, THROWN SIX TIMES (owner, v9 step 2) ────────────────────────
##
## A TAP ON THE CREATURE IS ONE THROW, and a throw is three coins at once. The
## four values are the four a coin oracle really has, with the odds three coins
## really give:
##
##   6  old yin,  a broken line that is MOVING    1/8
##   7  young yang, a solid line                  3/8
##   8  young yin,  a broken line                 3/8
##   9  old yang, a solid line that is MOVING     1/8
##
## THE DURATIONS ARE GONE. A short tap used to mean yin, a held press yang, and
## a second fast tap "moving" — three answers a thumb had to learn, two of them
## timed, and a person who tapped a shade slowly cast a different figure than the
## one they meant. The coins answer all three questions at once and a tap is just
## a tap: nothing on this glass reads how long a finger stayed.
##
## ── AND THE THROW IS SEEDED, SO A RECORD REPLAYS ────────────────────────────
##
## The value is not `randi()`. It is drawn from a `RandomNumberGenerator` seeded
## from three things the record itself carries or can be told — the SYNCED
## millisecond the tap landed on, the caster's id, and which of the six throws
## this is ([seed_of]) — so the same tap by the same phone at the same
## millisecond always draws the same value, and a cast can be replayed rather
## than merely believed. The global RNG is never touched: it is shared with every
## other node in the process and a cast that moved with somebody else's shuffle
## would be a divination nobody could check.
##
## Every throw is announced in the log as it lands (`cast: throw 3 = 9 moving`)
## and drawn on the stage with its digit beside it, so nothing about a cast is
## hidden even though the gesture is not a button.
##
## ── AND A CAST THAT IS ABANDONED IS NOT A CAST ──────────────────────────────
##
## Six taps is a long time to hold a glass. A cast with three throws on it and no
## thumb for TIMEOUT_MS is discarded whole — never half-signed, never persisted,
## never a half-figure left on the stage for the next person to finish.

const Ledger := preload("res://scripts/integration/cast_ledger.gd")
const Hexagram := preload("res://scripts/logic/q6/hexagram.gd")

const LINES := 6

## THE FOUR VALUES A THROW MAY BE, and there is no fifth. Written as the numbers
## the tradition writes them as, because those numbers are what a person reads
## off the glass and what a record carries.
const OLD_YIN := 6
const YOUNG_YANG := 7
const YOUNG_YIN := 8
const OLD_YANG := 9
const VALUES := [OLD_YIN, YOUNG_YANG, YOUNG_YIN, OLD_YANG]
## HOW MANY COINS. Three, each worth 2 or 3, summed — which is where 6..9 and
## the 1/8, 3/8, 3/8, 1/8 odds come from, rather than from a table of weights
## somebody would have to keep true.
const COINS := 3

## A CAST WITH NO THUMB ON IT FOR THIS LONG IS ABANDONED. Twenty seconds is
## generous for six taps and short enough that a phone put in a pocket mid-cast
## does not come back out holding a half-thrown figure.
const TIMEOUT_MS := 20000

## The record format, and it is versioned from its first line because it is
## signed: a reader that cannot tell version 1 from version 2 cannot check a
## signature it was not told the shape of. VERSION 2 carries the six THROWS
## rather than six bools and six marks — the lines and the marks are derived
## from them by one helper and are not written down twice.
const RECORD_VERSION := 2
## What made these six lines. `taps` is a thumb on the glass; a later step that
## casts from the six organs' votes writes its own word here, and the two are
## told apart forever after by this field alone.
const SOURCE_TAPS := "taps"
## The prefix that names a cast receipt's correlation id. A receipt's `c` field
## is normally an ask id; a cast never asked anybody anything, so its `c` says
## what it really settles — and no ask id can collide with it.
const CAST_AID := "cast:"
## Where the last cast is kept. A SIBLING of `user://surface.cfg`, for the
## reason that file gives about the consents: which surface a person likes and
## what they last threw are two different facts and live in two files.
const STORE_PATH := "user://cast.cfg"
const SECTION := "cast"

## One throw landed. `index` is 1..6 from the ground up, `value` one of [VALUES].
signal throw_made(index: int, value: int)
## Six lines, signed and kept. `record` is the CastRecord, `receipt` its receipt
## (empty when there was no ledger to sign with).
signal cast_done(record: Dictionary, receipt: Dictionary)
## A cast was abandoned and thrown away. Nothing was written.
signal cast_cancelled()
## Something the stage draws has moved. The surface redraws on this rather than
## on every frame.
signal cast_changed()

## Overridable so the suite never stamps on a real phone's last cast — the same
## idiom `ledger.state_path` and `practice.store_path` use.
var store_path := STORE_PATH
## (game) the line value for throw index i (6..9), from the one cast engine; unset: the old clock throw.
var feed: Callable = Callable()

## WHO CAST IT, WHEN, AND WHERE. Plain fields rather than callbacks: the wiring
## sets them from the shell once a frame, and a test sets them by hand. Nothing
## in this file reaches for a sensor, a fabric or a clock of its own.
var caster_id := ""
## What `chirp_sync` says this room's clocks differ by, in milliseconds. Folded
## into `when` so two phones that cast in the same minute agree that they did.
var clock_offset_ms := 0.0
## The last GPS fix, `{lat, lon, acc}`, or null when the Place organ has none.
## NULL AND NOT AN EMPTY DICTIONARY: "we do not know where" is a fact, and a
## record carrying `where: {}` reads as a place at zero degrees by zero.
var where: Variant = null

var _ledger: Node = null
var _tangle: Node = null

## THE SIX THROWS SO FAR, and the synced millisecond each one landed on. The
## moments are kept because they are half of each throw's seed: a cast that could
## not say when it was thrown could not be replayed.
var _throws: Array = []
var _at_ms: Array = []
var _n := 0
## When the finger went down, or -1 when no finger is on the glass.
var _down_ms := -1
## The last moment anything happened. The timeout is measured from here.
var _touch_ms := -1
## THE WALL CLOCK, OVERRIDABLE. -1 is "ask the system"; a test winds it by hand
## so the seeds — and therefore the values — are the same on every machine.
var wall_ms := -1

## The last cast this phone kept, and its receipt's hash. Empty until one is
## made or loaded.
var _last := {}
var _last_receipt := ""


func _init() -> void:
	_reset()


func attach(ledger_node: Node = null, tangle_node: Node = null) -> void:
	_ledger = ledger_node
	_tangle = tangle_node


# ── the record ──────────────────────────────────────────────────────────────


## A CAST, AS THE EIGHT FIELDS IT IS. `throws` is six values bottom-first, each
## one of [VALUES]; the six lines, the six moving marks and both hexagrams are
## DERIVED from them ([lines_from], [moving_from], [transformed_from]) and never
## stored twice, because two copies of one fact are two facts that can disagree.
##
## `primary` and `transformed` are King Wen numbers, written down so a reader
## that has no hexagram table can still say what was cast — and recomputed from
## the throws by anybody who has one.
##
## `witnesses` is empty and is in the format anyway, for the reason a receipt
## carries two parents it does nothing with: the day a second phone co-signs a
## cast the way `practice.gd` co-signs a session, the format does not break.
static func make_record(caster: String, when_unix: int, where_fix: Variant,
		throw_values: Array) -> Dictionary:
	var six := _six(throw_values)
	return {
		"v": RECORD_VERSION,
		"when": when_unix,
		"where": where_fix if where_fix is Dictionary else null,
		"throws": six,
		"primary": number_from(six),
		"transformed": transformed_number(six),
		"source": SOURCE_TAPS,
		"witnesses": [],
		"caster": caster,
	}


## Six values, padded and clamped to the four a coin throw may be. A record with
## a fifth value in it is not a record, and this is where that stops.
static func _six(a: Array) -> Array:
	var out: Array = []
	for i in LINES:
		var v: int = int(a[i]) if i < a.size() else YOUNG_YIN
		out.append(v if VALUES.has(v) else YOUNG_YIN)
	return out


# ── WHAT SIX THROWS MEAN, AND IT IS ONE HELPER EACH ─────────────────────────
#
# The lines, the marks, and the figure the cast walks toward all fall out of the
# six values, here and nowhere else. Every caller — the record, the glass, the
# card, the log — reads them through these four functions, so a cast cannot be
# read one way by the surface and another by the store.


## THE PRIMARY FIGURE'S SIX LINES, bottom-first, true for yang. 7 and 9 are
## solid; 6 and 8 are broken.
static func lines_from(throw_values: Array) -> Array:
	var out: Array = []
	for v: int in _six(throw_values):
		out.append(v == YOUNG_YANG or v == OLD_YANG)
	return out


## WHICH LINES ARE MOVING. The OLD ones — 6 and 9 — and only those.
static func moving_from(throw_values: Array) -> Array:
	var out: Array = []
	for v: int in _six(throw_values):
		out.append(v == OLD_YIN or v == OLD_YANG)
	return out


## THE TRANSFORMED FIGURE'S SIX LINES: the same lines with the moving ones
## turned over. 6 becomes yang, 9 becomes yin, and a figure with nothing moving
## transforms into itself — which is the honest answer and is what `holds` on the
## glass means.
static func transformed_from(throw_values: Array) -> Array:
	var six := _six(throw_values)
	var out: Array = []
	for i in LINES:
		var v: int = six[i]
		if v == OLD_YIN:
			out.append(true)
		elif v == OLD_YANG:
			out.append(false)
		else:
			out.append(v == YOUNG_YANG)
	return out


## Is anything moving at all? False means the bottom slot says `holds`.
static func any_moving(throw_values: Array) -> bool:
	return moving_from(throw_values).has(true)


static func number_from(throw_values: Array) -> int:
	return Hexagram.number(Hexagram.bits_from(lines_from(throw_values)))


static func transformed_number(throw_values: Array) -> int:
	return Hexagram.number(Hexagram.bits_from(transformed_from(throw_values)))


# ── THE COINS ───────────────────────────────────────────────────────────────


## THE SEED OF ONE THROW: the synced millisecond the tap landed on, who threw
## it, and which of the six it is. Three things, so two phones tapping in the
## same millisecond do not draw the same figure and one phone's six throws are
## six different draws rather than one repeated.
static func seed_of(when_ms: int, caster: String, index: int) -> int:
	return hash("hexy-throw|%d|%s|%d" % [when_ms, caster, index])


## ONE THROW, AND IT IS ALWAYS THE SAME THROW FOR THE SAME THREE FACTS. Three
## coins, each worth 2 or 3, summed — so 6 and 9 fall 1/8 of the time and 7 and
## 8 fall 3/8, which is what three coins really do.
##
## A RandomNumberGenerator OF ITS OWN, seeded explicitly. The global RNG belongs
## to the whole process and a cast drawn from it could never be replayed.
static func throw_value(when_ms: int, caster: String, index: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_of(when_ms, caster, index)
	var v := 0
	for i in COINS:
		v += 2 + rng.randi_range(0, 1)
	return v


## Shape only, and it is what a file read back off disk is put through before it
## is believed. Says nothing about whether the signature checks out.
static func is_record(r: Variant) -> bool:
	if not (r is Dictionary):
		return false
	var d: Dictionary = r
	for k in ["v", "when", "primary", "transformed"]:
		var n: Variant = d.get(k, null)
		if not (n is int or n is float):
			return false
	if not (d.get("caster", null) is String) or not (d.get("source", null) is String):
		return false
	for k in ["throws", "witnesses"]:
		if not (d.get(k, null) is Array):
			return false
	var t: Array = d["throws"]
	if t.size() != LINES:
		return false
	for v: Variant in t:
		if not (v is int or v is float) or not VALUES.has(int(v)):
			return false
	var w: Variant = d.get("where", null)
	return w == null or w is Dictionary


static func canonical(r: Dictionary) -> String:
	return "".join(PackedStringArray([
		"hexy-cast-v%d" % int(r.get("v", 0)),
		String(r.get("caster", "")),
		str(int(r.get("when", 0))),
		String(r.get("source", "")),
		_throws_string(r.get("throws", [])),
		_where_string(r.get("where", null)),
	]))


## The six throws as six digits, bottom-first. The lines and the marks are not
## hashed beside them: they ARE the throws, and hashing a derivation twice is
## how a record ends up with two answers to one question.
static func _throws_string(a: Variant) -> String:
	var s := ""
	for v: int in _six(a if a is Array else []):
		s += str(v)
	return s


static func _where_string(w: Variant) -> String:
	if not (w is Dictionary):
		return "-"
	var d: Dictionary = w
	return "%.6f,%.6f,%.2f" % [float(d.get("lat", 0.0)), float(d.get("lon", 0.0)),
		float(d.get("acc", 0.0))]


## THE CAST'S NAME. One hash domain, taken with the ledger's own machinery
## rather than a second copy of it — sha256, truncated to 128 bits, base64.
static func record_hash(r: Dictionary) -> String:
	return Ledger.short_hash(canonical(r).to_utf8_buffer())


## The figure, as the six bits `hexagram.gd` counts in.
static func bits_of(r: Dictionary) -> int:
	return Hexagram.bits_from(lines_from(r.get("throws", [])))


## The King Wen number of a cast. Zero for a record with nothing in it.
static func number_of(r: Dictionary) -> int:
	return int(r.get("primary", 0)) if r.has("primary") else number_from(
		r.get("throws", []))


## The number the cast walks toward — its own number again when nothing moves.
static func transformed_of(r: Dictionary) -> int:
	return int(r.get("transformed", 0)) if r.has("transformed") else \
		transformed_number(r.get("throws", []))


## The six lines and the six marks of a kept record, for a glass to draw.
static func lines_of(r: Dictionary) -> Array:
	return lines_from(r.get("throws", []))


static func moving_of(r: Dictionary) -> Array:
	return moving_from(r.get("throws", []))


static func transformed_lines_of(r: Dictionary) -> Array:
	return transformed_from(r.get("throws", []))


## THE SYNCED SECOND. `unix_ms` is this phone's own wall clock in milliseconds
## and `offset_ms` is what the room's clocks differ by (`chirp_sync`'s median,
## zero when nobody has chirped). Folded here rather than at the call site so
## the record and the receipt that carries it never disagree by a rounding.
static func synced_unix(unix_ms: int, offset_ms: float) -> int:
	return int(floor((float(unix_ms) + offset_ms) / 1000.0))


# ── the gesture ─────────────────────────────────────────────────────────────


func active() -> bool:
	return _n > 0 or _down_ms >= 0


## The six throws so far, padded with zeroes for the ones not yet made.
func throws() -> Array:
	return _throws.duplicate()


## The moment each throw landed on, which is half of its seed. A caller with
## these and the caster id can draw the same six values again.
func throw_moments() -> Array:
	return _at_ms.duplicate()


func lines() -> Array:
	return lines_from(_throws)


func moving() -> Array:
	return moving_from(_throws)


func drawn() -> int:
	return _n


func last() -> Dictionary:
	return _last.duplicate(true)


func last_receipt() -> String:
	return _last_receipt


## A FINGER WENT DOWN ON THE CREATURE. `now_ms` is a monotonic millisecond
## count — the caller's, never one taken here, so a test winds it by hand and the
## phone passes `Clock.now_ms()`.
##
## A second down with no up between them is the same finger arriving twice (the
## mouse Godot emulates from touch); the state machine absorbs it rather than a
## timer, which is why nothing here is scheduled. Nothing is drawn on the way
## down: a throw is made when the finger comes OFF.
func press(now_ms: int) -> void:
	if _down_ms >= 0 or _n >= LINES:
		return
	_down_ms = now_ms
	_touch_ms = now_ms


## THE FINGER WANDERED OFF THE TARGET IT LANDED ON. Not a release: nothing is
## drawn, nothing is marked, and the machine is simply told there is no finger
## on the creature any more. The surface calls it when a press that went down on
## the body comes up somewhere else, which is the same rule a Button keeps.
func abandon_press() -> void:
	if _down_ms < 0:
		return
	_down_ms = -1


## THE FINGER CAME OFF, AND THAT IS ONE THROW. How long it was down is not read
## and is not a question this glass asks any more: three coins answer yin, yang
## and moving at once.
##
## THE SEED IS TAKEN HERE, off the synced wall clock, because the millisecond the
## tap landed on is the thing that has to be recoverable — not the millisecond
## the record happened to be signed at.
func release(_now_ms: int) -> void:
	if _down_ms < 0:
		return
	_down_ms = -1
	_touch_ms = _now_ms
	if _n >= LINES:
		return
	var at := synced_ms()
	# (game) the one cast engine (q6/cast.gd: shake + brain coins) hands the line in through
	# `feed`; the clock throw is only the old record's replay for a caller with no feed
	var v: int = int(feed.call(_n)) if feed.is_valid() else throw_value(at, caster_id, _n)
	_throws[_n] = v
	_at_ms[_n] = at
	_n += 1
	throw_made.emit(_n, v)
	cast_changed.emit()
	if _n >= LINES:
		_commit()


## THIS PHONE'S WALL CLOCK IN MILLISECONDS, plus whatever the room's clocks
## differ by. Overridable by [wall_ms] so a test draws the same values on every
## machine; nothing else in this file asks the world what time it is.
func synced_ms() -> int:
	if wall_ms >= 0:
		return wall_ms
	return int(round(float(Clock.wall_now_ms()) + clock_offset_ms))


## ONCE A FRAME, from the same place the surface is fitted. Two comparisons, and
## it is the only thing in this file that watches a clock go by.
##
## THE SIXTH THROW COMMITS THE INSTANT IT LANDS. Nothing is waited out any more:
## there is no second tap that could still change a line, so a cast that is six
## throws long is finished.
func tick(now_ms: int) -> void:
	if not active():
		return
	if _touch_ms >= 0 and now_ms - _touch_ms >= TIMEOUT_MS:
		cancel()


## THROW IT AWAY WHOLE. Nothing is signed, nothing is written, and the stage
## goes back to six ghosts.
func cancel() -> void:
	if not active():
		return
	_reset()
	cast_cancelled.emit()
	cast_changed.emit()


func _reset() -> void:
	_throws = [0, 0, 0, 0, 0, 0]
	_at_ms = [0, 0, 0, 0, 0, 0]
	_n = 0
	_down_ms = -1
	_touch_ms = -1


# ── signing, and keeping ────────────────────────────────────────────────────


func _commit() -> void:
	var rec := make_record(caster_id,
		synced_unix(synced_ms(), 0.0), where, _throws)
	_reset()
	var receipt := sign_record(rec)
	_last = rec
	_last_receipt = Ledger.receipt_hash(receipt) if not receipt.is_empty() else ""
	save_state()
	cast_done.emit(rec.duplicate(true), receipt.duplicate(true))
	cast_changed.emit()


## SIGN IT THE WAY THIS REPO SIGNS THINGS, which is to say: as a receipt, with
## the one device key `ledger.gd` already owns, appended to the tangle
## `tangle.gd` already keeps and syncs.
##
## WHY A RECEIPT AND NOT A SECOND FORMAT. The tangle is this phone's append-only
## store of signed facts; it already survives a reboot, already merges after a
## partition, and already has a wire format two phones agree on. A cast is a
## signed fact. A parallel "cast log" would be a second store with a second save
## file, a second merge rule and a second set of bugs.
##
## IT MOVES NO 機. `a` and `b` are both the caster and `ji` is zero, so
## `tangle.balances()` — which debits the asker and credits the answerer — folds
## it to nothing whichever way it is read. Casting is not a favour anybody owes.
func sign_record(rec: Dictionary) -> Dictionary:
	if _ledger == null:
		return {}
	var h := record_hash(rec)
	var parents: Array = _tangle.select_parents() if _tangle != null else ["", ""]
	var r := Ledger.make_receipt(caster_id, caster_id, CAST_AID + h, h, 0,
		int(rec.get("when", 0)), parents, Ledger.key_id(_ledger.public_key()))
	r["sg"] = _ledger.sign_bytes(Ledger.canonical(r).to_utf8_buffer())
	if String(r["sg"]) == "":
		return {}
	if _tangle != null:
		_tangle.add(r)
	return r


## Is this receipt really the one that signed this record? The two halves a
## reader has to put together: the signature checks out against the key, AND the
## hash it was taken over is this record's own.
static func receipt_matches(rec: Dictionary, r: Dictionary, pub_b64: String) -> bool:
	if rec.is_empty() or r.is_empty():
		return false
	var h := record_hash(rec)
	if String(r.get("h", "")) != h or String(r.get("c", "")) != CAST_AID + h:
		return false
	return Ledger.verify(r, pub_b64)


# ── it survives a reboot ────────────────────────────────────────────────────


## THE SAME IDIOM `surface.cfg` AND `identity.cfg` USE. A ConfigFile with one
## section in it, because what is being kept is one small fact and a JSON blob
## would be a second format for no gain.
func save_state() -> bool:
	var cfg := ConfigFile.new()
	cfg.load(store_path)
	cfg.set_value(SECTION, "record", _last)
	cfg.set_value(SECTION, "receipt", _last_receipt)
	return cfg.save(store_path) == OK


## A TORN OR HAND-EDITED FILE READS AS A PHONE THAT HAS NEVER CAST — never as a
## crash, and never as a figure nobody threw. The same rule `practice.load_state`
## keeps about facts it cannot believe.
func load_state() -> bool:
	_last = {}
	_last_receipt = ""
	var cfg := ConfigFile.new()
	if cfg.load(store_path) != OK:
		return false
	var r: Variant = cfg.get_value(SECTION, "record", {})
	if not is_record(r):
		return false
	_last = (r as Dictionary).duplicate(true)
	_last_receipt = String(cfg.get_value(SECTION, "receipt", ""))
	return true


## One line for the log and for the panel.
func line() -> String:
	if active():
		return "cast: %d/6" % _n
	if _last.is_empty():
		return "cast: none"
	return "cast: %d" % number_of(_last)
