extends Node
## (port batch 6) 04 LEARN: WHAT HEXY KNOWS — the original's inside dashboard
## (scripts/integration/inside_dashboard.gd, ix64-hexy scripts/shell/inside_dashboard.gd,
## copied verbatim in batch 5), opened when Learn comes to the front.
##
## Glue only: the panel is ix64-hexy's, unchanged, and it is fed and wired here the way
## ix64-hexy feeds and wires it — every function below is the original's, verbatim where
## marked, with the shell's members (`m.<organ>`) adapted to the port's own state:
##
##   ix64-hexy scripts/shell/oracle_wiring.gd
##     L438-446  _setup_inside            verbatim but for the classic switch (the cube is it here)
##     L460-468  open_inside / close_inside   verbatim
##     L590-601  _on_inside_addon / _addons_now   verbatim
##     L604-617  _on_inside_consent       the four seams it presses, below
##     L622-625  refresh_inside           verbatim
##     L630-655  inside_snapshot          verbatim keys; each field read off the port (below)
##     L660-901  _needs_now .. build_id   verbatim words; the members they read adapted
##     L339-356  _room_offset_ms          verbatim (m.chirp_sync = the port shell's chirp_sync)
##   ix64-hexy scripts/shell/sense_wiring.gd
##     L211-213 / L308-320 / L531-533  the body / vision / voice consent seams (set + remember)
##   ix64-hexy scripts/shell/mind_wiring.gd
##     L530-551  on_workshop_agent        ConsentsScript.remember(AGENT, on) and the print; the
##               agent loop, its conversation window, the transcript and the turn machine it
##               also resets are not in the port (agent_loop / turn_machine: not carried).
##     L165-170  _mind_woke               "loaded" is the port's own loaded voice (the chat
##               model state the actions tick keeps: tick.chat.model), never a hope.
##
## WHERE EACH SNAPSHOT FIELD COMES FROM IN THE PORT (a field with no port source is left out of
## the dictionary, and the panel draws it the way the original draws a missing reading):
##   needs     the ring tick's six need levels (model.tick.needs, the Spine's six lines)
##   senses    motion: Godot's accelerometer and the senses' screen_on; place: actions.place
##             (IxLoc) and its last fix; vision: the shell's WorldSense; audio: IxVoice, the
##             live mic and the voice consent; radar: the mesh and the shell's presence.visitors;
##             clock: the shell's chirp_sync
##   consents  the four keys of consents.json (vision: WorldSense.consented())
##   clock     chirp_sync's pair offsets (median), synced when any peer's offset is known
##   mesh      presence.visitors, by Identity.short_name
##   model     the loaded voice: its pack dir (ModelStore.pack_for(tier).dir) and loaded yes/no
##   caster    the Reflect cast's caster, else Identity.stable_fabric_id
##   build     application/config/version
##   cast      the Reflect oracle's last cast (reflect_oracle.gd surface.cast)
##   addons    oracle_surface.addon_on, per organ
##
## Not carried: the classic surface (the panel's `[ classic surface ]` closes it: the cube is
## the classic surface here), the floating bar's settings door, the workshop refresh, the
## creature organ (the port's needs come from the ring tick), the agent's own `enabled` flag.
##
## Proof lines (logcat):
##   hexy proof: inside_shown face=learn rows=<n>
##   hexy proof: inside_section name=<needs|senses|consents|facts|addons> source=<what> real=<n> empty=<n>
##   hexy proof: inside_closed

const InsideScript = preload("res://scripts/integration/inside_dashboard.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const OracleSurfaceScript = preload("res://scripts/integration/oracle_surface.gd")
const CastScript = preload("res://scripts/integration/oracle_cast.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const ConsentsScript = preload("res://scripts/logic/senses/consents.gd")
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")
const AmbientScript = preload("res://scripts/logic/brain/ambient_sense.gd")
const HandInsScript = preload("res://scripts/integration/hand_ins.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

const LEARN_STATE: int = 4
const VOICE_LOADED: String = "loaded"

## Callables the view hands in: the model, the ring, the net shell, the Reflect oracle
## (each may answer null).
var model_of: Callable = Callable()
var ring_of: Callable = Callable()
var shell_of: Callable = Callable()
var oracle_of: Callable = Callable()

## THE PANEL `[ inside ]` OPENS (oracle_wiring L61).
var inside = null
var _was_learn := false
var _said := {}


func _ready() -> void:
	_setup_inside()


## Learn coming to the front opens the panel; Learn leaving takes it down with it (oracle_wiring
## set_oracle L181-185: the panel goes with the glass it belongs to). `[ back ]` closes it and it
## stays closed until Learn comes to the front again.
func _process(_delta: float) -> void:
	var learn := shown()
	if learn and not _was_learn:
		open_inside()
	elif not learn and _was_learn:
		close_inside()
	_was_learn = learn


func shown() -> bool:
	var m: Object = _m()
	return m != null and int(m.get("state")) == LEARN_STATE


# ── oracle_wiring L438-468 ──────────────────────────────────────────────────


func _setup_inside() -> void:
	inside = InsideScript.new()
	inside.consent_set.connect(_on_inside_consent)
	inside.addon_set.connect(_on_inside_addon)
	# (port) no classic surface to go back to: the cube is it, so the road back closes.
	inside.classic_asked.connect(close_inside)
	inside.refresh_asked.connect(refresh_inside)
	inside.closed.connect(func(): ProofScript.raw("inside_closed"))
	add_child(inside)


func open_inside() -> void:
	if inside == null:
		return
	_said = {}
	inside.open()
	ProofScript.raw("inside_shown face=learn rows=%d" % InsideScript.row_keys().size())


func close_inside() -> void:
	if inside != null:
		inside.close()


# ── oracle_wiring L590-625 ──────────────────────────────────────────────────


func _on_inside_addon(organ: String, on: bool) -> void:
	OracleSurfaceScript.remember_addon(organ, on)
	refresh_inside()


func _addons_now() -> Dictionary:
	var out := {}
	for organ: String in InsideScript.ORGANS:
		out[organ] = OracleSurfaceScript.addon_on(organ)
	return out


## The four seams the original presses (sense_wiring / mind_wiring, see the header).
func _on_inside_consent(key: String, on: bool) -> void:
	match key:
		ConsentsScript.VOICE:
			ConsentsScript.remember(ConsentsScript.VOICE, on)
		ConsentsScript.VISION:
			var w: Object = _world()
			if w != null:
				w.set_consent(on)
			ConsentsScript.remember(ConsentsScript.VISION, on)
		ConsentsScript.BODY:
			ConsentsScript.remember(ConsentsScript.BODY, on)
		ConsentsScript.AGENT:
			ConsentsScript.remember(ConsentsScript.AGENT, on)
			print("agent: ", "on" if on else "off")
		_:
			print("inside: no such consent - ", key)
			return
	refresh_inside()


func refresh_inside() -> void:
	if inside == null or not inside.is_open():
		return
	var snap := inside_snapshot()
	inside.refresh(snap)
	_proof_sections(snap)


# ── oracle_wiring L630-655: THE SNAPSHOT ────────────────────────────────────


func inside_snapshot() -> Dictionary:
	var snap := {
		"needs": _needs_now(),
		"senses": _senses_now(),
		"consents": {
			ConsentsScript.VOICE: ConsentsScript.resolve(ConsentsScript.VOICE, false),
			ConsentsScript.VISION: _world() != null and bool(_world().consented()),
			ConsentsScript.BODY: ConsentsScript.resolve(ConsentsScript.BODY, true),
			ConsentsScript.AGENT: ConsentsScript.resolve(ConsentsScript.AGENT, true),  # main.gd L560: the agent defaults ON
		},
		"clock": {"offset_ms": _room_offset_ms(), "synced": _clock_synced()},
		"mesh": {"count": _peer_names().size(), "names": _peer_names()},
		"caster": _caster(),
		"build": build_id(),
		"cast": _cast_now(),
		"addons": _addons_now(),
	}
	var model := _model_now()
	if not model.is_empty():
		snap["model"] = model
	return snap


## The six needs as fullness, 0..1, by their plain names: the ring tick's six levels in line
## order (the same read reflect_oracle feeds the mandala). A need with no level is left out.
func _needs_now() -> Dictionary:
	var out := {}
	var needs: Variant = _tick().get("needs")
	if not (needs is Array) or (needs as Array).size() != InsideScript.NEEDS.size():
		return out
	for i in InsideScript.NEEDS.size():
		if needs[i] != null:
			out[String(InsideScript.NEEDS[i])] = float(needs[i])
	return out


func _senses_now() -> Dictionary:
	return {
		"motion": {"plugin": _motion_plugin(), "reading": _motion_line(),
			"live": _moving_now(), "screen": _app_on_screen()},
		"place": {"plugin": _place_plugin(), "reading": _place_line(),
			"live": _last_fix() != null},
		"vision": {"plugin": _world() != null and bool(_world().available()),
			"reading": _vision_line(), "live": _vision_live()},
		"audio": {"plugin": HandInsScript.ixvoice() != null,
			"reading": _audio_line(), "live": _audio_live()},
		"radar": {"plugin": _mesh_running(), "reading": _radar_line(),
			"live": not _peer_names().is_empty()},
		"clock": {"plugin": _chirp_sync() != null, "reading": _clock_line(),
			"live": _clock_synced()},
	}


func _moving_now() -> bool:
	var mag := _accel().length()
	if mag <= 0.0:
		return false
	return absf(mag - AmbientScript.GRAVITY_MS2) >= AmbientScript.WALK_DEV_MS2


## (port) the senses' screen_on is the port's "app on the glass".
func _app_on_screen() -> bool:
	var r: Object = _ring()
	return r != null and r.get("senses") != null and bool(r.senses.screen_on())


func _vision_live() -> bool:
	var w: Object = _world()
	if w == null or not w.consented():
		return false
	return w.lens_open() or w.find_armed()


## (port) the ear is open when the live mic is (tick.mic_open), with the voice consent.
func _audio_live() -> bool:
	return ConsentsScript.resolve(ConsentsScript.VOICE, false) and bool(_tick().get("mic_open", false))


func _motion_plugin() -> bool:
	return bool(ProjectSettings.get_setting(
		"input_devices/sensors/enable_accelerometer", false))


func _motion_line() -> String:
	var mag := _accel().length()
	if mag <= 0.0:
		return "no reading · screen %s" % _screen_word()
	var dev := absf(mag - AmbientScript.GRAVITY_MS2)
	var word := "moving" if dev >= AmbientScript.WALK_DEV_MS2 else "still"
	return "%s · %.2f g · screen %s" % [word, mag / AmbientScript.GRAVITY_MS2,
		_screen_word()]


func _screen_word() -> String:
	var r: Object = _ring()
	if r == null or r.get("senses") == null:
		return "?"
	return "on" if bool(r.senses.screen_on()) else "off"


## (port) the place organ is the actions' IxLoc reader; its fix is stamped on the ring clock.
func _place_plugin() -> bool:
	var a: Object = _actions()
	return a != null and bool(a.place_reader())


func _last_fix() -> Variant:
	var a: Object = _actions()
	if a == null:
		return null
	var fix: Variant = a.get("_fix")
	return null if not (fix is Dictionary) or (fix as Dictionary).is_empty() else fix


func _place_line() -> String:
	var fix: Variant = _last_fix()
	if fix == null:
		return "no fix"
	var r: Object = _ring()
	if r == null or not (fix as Dictionary).has("at_ms"):
		return "fix · age unknown"
	var age := float(int(r.clock_ms()) - int(fix["at_ms"])) / 1000.0
	return "fix · %.0f s old" % age


func _vision_line() -> String:
	var w: Object = _world()
	if w == null:
		return "unknown"
	if not w.consented():
		return "lens closed · no consent"
	var open_word := "lens open" if w.lens_open() else "lens closed"
	if w.find_armed():
		return "%s · finding %s" % [open_word, w.find_target()]
	return open_word


func _audio_line() -> String:
	var parts: Array = []
	parts.append("ear open" if bool(_tick().get("mic_open", false)) else "ear closed")
	var s: Object = _shell()
	var speaking: bool = s != null and s.get("ear") != null and bool(s.ear.speaking())
	parts.append("speaking" if speaking else "quiet")
	if not ConsentsScript.resolve(ConsentsScript.VOICE, false):
		parts.append("no consent")
	return " · ".join(PackedStringArray(parts))


func _radar_line() -> String:
	var names := _peer_names()
	if names.is_empty():
		return "0 peers"
	return "%d peers · %s" % [names.size(), ", ".join(PackedStringArray(names))]


func _clock_line() -> String:
	return InsideScript.clock_line(
		{"offset_ms": _room_offset_ms(), "synced": _clock_synced()})


func _peer_names() -> Array:
	var out: Array = []
	var s: Object = _shell()
	if s == null or s.get("presence") == null:
		return out
	for fid: String in s.presence.visitors:
		var info: Dictionary = s.presence.visitors[fid]
		var who := String(info.get("name", ""))
		out.append(who if who != "" else IdentityScript.short_name(fid))
	out.sort()
	return out


func _clock_synced() -> bool:
	var cs: Object = _chirp_sync()
	if cs == null or not cs.has_method("clock"):
		return false
	var clock = cs.clock()
	if clock == null or not clock.has_method("peers"):
		return false
	for peer: Variant in clock.peers():
		if not is_nan(cs.pair_offset_ms(String(peer))):
			return true
	return false


func _room_offset_ms() -> float:
	var cs: Object = _chirp_sync()
	if cs == null or not cs.has_method("pair_offset_ms"):
		return 0.0
	var clock = cs.clock() if cs.has_method("clock") else null
	if clock == null or not clock.has_method("peers"):
		return 0.0
	var offs: Array = []
	for peer: Variant in clock.peers():
		var v: float = cs.pair_offset_ms(String(peer))
		if not is_nan(v):
			offs.append(v)
	if offs.is_empty():
		return 0.0
	offs.sort()
	var mid := offs.size() / 2
	if offs.size() % 2 == 1:
		return float(offs[mid])
	return (float(offs[mid - 1]) + float(offs[mid])) / 2.0


## (port) WHAT WOULD ACTUALLY ANSWER: the voice the actions tick keeps (tick.chat.model, its
## state and tier); the name is that tier's pack dir. No tier picked: no model field at all.
func _model_now() -> Dictionary:
	var chat: Variant = _tick().get("chat")
	var model: Variant = (chat as Dictionary).get("model") if chat is Dictionary else null
	if not (model is Dictionary):
		return {}
	var tier: Variant = (model as Dictionary).get("tier")
	var name := ""
	if tier is String and String(tier) != "":
		name = String(ModelStoreScript.pack_for(String(tier)).get("dir", tier))
	return {"name": name, "loaded": String((model as Dictionary).get("state", "")) == VOICE_LOADED}


func _caster() -> String:
	var o: Object = _oracle()
	var c: String = String(o.get("_caster")) if o != null and o.get("_caster") != null else ""
	return c if c != "" else IdentityScript.stable_fabric_id()


func _cast_now() -> Dictionary:
	var o: Object = _oracle()
	var c: Object = o.get("cast") if o != null else null
	if c == null:
		return {}
	var rec: Dictionary = c.last()
	if rec.is_empty():
		return {}
	return {
		"number": CastScript.number_of(rec),
		"when": int(rec.get("when", 0)),
		"signer": c.last_receipt().substr(0, 8),
	}


func build_id() -> String:
	return String(ProjectSettings.get_setting("application/config/version", ""))


# ── the proof: each section, its source, real values vs empty ──────────────


static func section_counts(snap: Dictionary) -> Array:
	var needs: Dictionary = snap.get("needs", {})
	var senses: Dictionary = snap.get("senses", {})
	var plugins := 0
	for organ: String in InsideScript.ORGANS:
		if bool((senses.get(organ, {}) as Dictionary).get("plugin", false)):
			plugins += 1
	var consents: Dictionary = snap.get("consents", {})
	var facts := 0
	if bool((snap.get("clock", {}) as Dictionary).get("synced", false)):
		facts += 1
	if int((snap.get("mesh", {}) as Dictionary).get("count", 0)) > 0:
		facts += 1
	if bool((snap.get("model", {}) as Dictionary).get("loaded", false)):
		facts += 1
	if String(snap.get("caster", "")) != "":
		facts += 1
	if String(snap.get("build", "")) != "":
		facts += 1
	if int((snap.get("cast", {}) as Dictionary).get("number", 0)) > 0:
		facts += 1
	return [
		["needs", "ring.tick.needs", needs.size(), InsideScript.NEEDS.size() - needs.size()],
		["senses", "plugins(accel,ixloc,world,ixvoice,mesh,chirp)", plugins, InsideScript.ORGANS.size() - plugins],
		["consents", "consents.json+world", consents.size(), InsideScript.CONSENTS.size() - consents.size()],
		["facts", "chirp_sync,presence,tick.chat.model,identity,version,cast", facts, 6 - facts],
		["addons", "oracle_surface.addon_on", plugins, InsideScript.ORGANS.size() - plugins],
	]


func _proof_sections(snap: Dictionary) -> void:
	for s: Array in section_counts(snap):
		var line := "inside_section name=%s source=%s real=%d empty=%d" % s
		if _said.get(s[0]) == line:
			continue
		_said[s[0]] = line
		ProofScript.raw(line)


# ── the port's members ──────────────────────────────────────────────────────


func _m() -> Object:
	return model_of.call() if model_of.is_valid() else null


func _tick() -> Dictionary:
	var m: Object = _m()
	var t: Variant = m.get("tick") if m != null else null
	return t if t is Dictionary else {}


func _ring() -> Object:
	return ring_of.call() if ring_of.is_valid() else null


func _actions() -> Object:
	var r: Object = _ring()
	return r.get("actions") if r != null else null


func _mesh_running() -> bool:
	var r: Object = _ring()
	var mesh: Object = r.get("mesh") if r != null else null
	return mesh != null and bool(mesh.get("started"))


func _shell() -> Object:
	return shell_of.call() if shell_of.is_valid() else null


func _world() -> Object:
	var s: Object = _shell()
	return s.get("world") if s != null else null


func _chirp_sync() -> Object:
	var s: Object = _shell()
	return s.get("chirp_sync") if s != null else null


func _oracle() -> Object:
	return oracle_of.call() if oracle_of.is_valid() else null


## The accelerometer through the one motion seam; the zero vector when absent.
func _accel() -> Vector3:
	var a: Variant = MotionSeam.accelerometer()
	return a if a is Vector3 else Vector3.ZERO
