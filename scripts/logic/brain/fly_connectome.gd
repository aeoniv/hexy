class_name FlyConnectome
extends RefCounted

## N7 -- TIER TWO. The same fly, stepped as a connectome instead of a sketch.
##
## This file is a DOOR, not a circuit. It exposes exactly the surface FlyBrain
## exposes -- same methods, same arity, same signal, same state() keys -- so
## Character swaps one for the other in one line and nothing above it learns
## which tier ran. The only new key in state() is `tier`.
##
## WHAT IS UNDERNEATH:
##
##   senses -> FlyBrain.route_sense()        the ONE router, reused verbatim
##                |
##                +-- the 16 pending slots, injected into neuron groups
##                       |
##                       +-- IxMnn.ffbrain_step   (Android, canonical IxMnn runtime and a pack)
##                       +-- FlyConnectomeRef     (everywhere else)
##                              |
##                              +-- role-tagged read-outs -> state()
##
## A FlyBrain instance is COMPOSED, and it is composed for three things and no
## others: its router, its optic lobe (an image filter, not a connectome
## region -- LPLC2 takes its drive from it), and its circadian clock's phase
## NAMES. The five sketch circuits are not stepped here; the composed brain's
## feed() is never called. What the connectome cannot answer -- a role tag the
## manifest does not carry -- falls back to the composed brain's own value, so a
## short manifest degrades rather than crashes.
##
## Plasticity in this tier is KC -> MBON only, in a small matrix owned by this
## file, under fly_mushroom_body.gd's rule and its REWARDS table. THE CONNECTOME
## WEIGHTS ARE READ-ONLY: nothing here writes back into the pack.

const LinesScript = preload("res://scripts/logic/brain/lines.gd")
var line_readout: RefCounted = LinesScript.new()
var line_input: Dictionary = {}
var heading_drive: Dictionary = {}

const FlyBrainScript := preload("res://scripts/logic/brain/fly_brain.gd")
const FlyConnectomeRefScript := preload("res://scripts/logic/brain/fly_connectome_ref.gd")
const FlyMushroomBodyScript := preload("res://scripts/logic/brain/fly_mushroom_body.gd")

## Re-emitted the way FlyBrain re-emits it, so a listener cannot tell the tiers
## apart. In this tier the giant fibre is a pair of read-out neurons, not the
## sketch reflex, and the latch below is what makes one crossing one startle.
signal startled(intensity: float, reason: String)

## The pack this tier looks for, next to the qwen weights.
const PACK_DIR_NAME := "ffbrain-flywire-v2"
const WEIGHTS_FILE := "weights.csr"
const MANIFEST_FILE := "manifest.json"
## THE PACK INSIDE THE APP (B1 slice 3). It ships in the export, in the
## project's packs folder, which belongs to the shell (the layer table): the
## shell hands its directory to install_bundled_pack() on first launch, and the
## pack is copied once to bundled_install_root, a real directory, because the
## native loader (IxMnn ffbrain_load) opens files by an OS path and cannot read
## the files packed inside the APK.
const SUMS_FILE := "SHA256SUMS"
## Where the bundled pack is installed (user://models/<PACK_DIR_NAME>), and the
## first normal place resolve_pack_dir() looks. A test that boots the app points it at
## its own folder (tests/integration/support/isolate.gd) and removes it after.
static var bundled_install_root: String = "user://models"

## FFBrain shares the one exact IxMnn handshake with the rest of the runtime.
## The /8 Kotlin surface still owns ffbrain_load/step/count/release.
## PORT CUT (s1 brain): the frozen file read this from MnnRuntime.REQUIRES
## (scripts/brain/mnn_runtime.gd), which is the voice tech's file and brain may
## not load voice. The literal is the value REQUIRES held at cb18a61; the voice
## step, which owns MnnRuntime, must keep the two equal (the frozen
## test_connectome_plugin_compatibility asserts exactly that and is deferred to
## it).
const REQUIRED_PLUGIN_VERSION: String = "ixmnn/10"

## The plugin's version answer, the way scripts/seam.gd's version_of() reads it
## (PORT CUT: inlined, seam.gd preloads the voice runtime). Never null: a node
## that cannot answer reports UNKNOWN_PLUGIN_VERSION.
const UNKNOWN_PLUGIN_VERSION := "(no plugin_version — the aar predates the handshake)"


static func _version_of(node: Object) -> String:
	if node == null:
		return UNKNOWN_PLUGIN_VERSION
	var got: Variant = node.call("plugin_version")
	if typeof(got) != TYPE_STRING or String(got).is_empty():
		return UNKNOWN_PLUGIN_VERSION
	return String(got)

## A HEADLESS TEST'S WAY IN. Set to a pack directory and every resolve below
## takes it instead of the ModelStore path. Empty means "ask ModelStore".
static var override_pack_dir: String = ""

## PORT CUT (s1 brain): THE MODELS DIRECTORY, HANDED IN. The frozen resolve
## asked ModelStore.get_external_storage_dir() (scripts/brain/model_store.gd,
## the voice tech's file). Whoever owns ModelStore hands its answer in here.
## Empty -- the default -- is what ModelStore answers on every desktop:
## "user://models", which the resolve below already tries, so with nothing
## handed in desktop behaviour is the frozen one. On Android the frozen code
## also tried /storage/emulated/0/Android/data/<pkg>/files/<pack>; that
## candidate exists only once the shell hands the directory in.
static var external_models_dir: String = ""

## Everything the injection table scales by. One number, so a tier that shouts
## can be quieted without touching ten rows.
const INJECT_GAIN := 2.0
## The compass is a pull, not a seizure: its cosine lands at half gain.
const COMPASS_WEIGHT := 0.5

## -- THE RING'S GAIN CONTROL AND ITS TONIC -----------------------------------
##
## A ring attractor needs two things this adapter cannot get from every pack:
## a tonic excitation that keeps the EPG cells alive with no sense at all, and
## a ceiling that keeps them off the integrator's clamp. The TOY pack carries
## its own pedestal in the weights (EPG_BIAS) and needs neither; the FlyWire
## pack carries no bias at all, so with zero input its ring is silent and with
## a strong input two of its eight wedges pin at V_CLAMP -- and a pinned wedge
## has no contrast, so the population vector flattens.
##
## ONE loop does both. Every step the mean EPG potential is measured. Below
## EPG_WAKE_FRAC of the clamp the ring counts as ASLEEP and a single uniform
## tonic is walked up until it wakes; the moment it is awake the tonic walks
## straight back to zero, because the pack's own recurrence holds the bump from
## there. The threshold is deliberately a WAKE line and not a set-point: a pack
## that lights itself -- the toy, whose EPG_BIAS is a pedestal in the weights --
## is above it from the first frame, so it runs at tonic 0 and gain 1 and this
## loop never touches it. Above EPG_CEILING_FRAC the whole wedge injection
## (tonic, compass cosine and the yaw shift) is scaled down instead.
const V_CLAMP := 8.0
const EPG_WAKE_FRAC := 0.05
const EPG_CEILING_FRAC := 0.75
const EPG_TONIC_MAX := 2.0
## How fast the tonic walks, per second, toward its target.
const EPG_TONIC_RATE := 4.0

## The per-wedge P-EN shift. When a pack tags its P-EN cells by azimuth
## (`sensory_pen_l_w<k>` / `sensory_pen_r_w<k>`) the yaw is injected AT A
## WEDGE rather than into a hemisphere: +yaw excites the P-EN of the wedge one
## step ahead of the bump and suppresses the wedge one step behind it, on BOTH
## sides. Driving both sides equally is deliberate -- it makes the push depend
## on the azimuth we aim at and not on the pack's own left/right shift
## convention, which is what let the FlyWire pack turn the wrong way while the
## toy turned the right way. PEN_WEDGE_SIGN then fixes the remaining freedom so
## that +yaw raises heading_rad on every pack, matching FlyBrain.
## PEN_WEDGE_GAIN is the drive put on those cells; PEN_WEDGE_LEAD is how many
## wedges ahead of the bump it is aimed. On the FlyWire pack the lead, not the
## gain, is what sets the size of the turn, and that is worth saying plainly:
## the pack's EPG recurrence runs at a SATURATED fixed point (two of eight
## wedge means sit on V_CLAMP with no input at all), so the bump does not
## integrate a rate -- it snaps to the lattice site the drive names and then
## stops, for any gain above the threshold near 11 and any duration. Swept on
## the real pack at +0.5 rad/s for 4 s: lead 1 -> +1.02 rad, lead 2 -> +2.10
## rad, lead 3 -> +0.17 (it falls over the far side). Lead 2 is therefore what
## puts the FlyWire pack on the toy's own number (+1.87) and on FlyBrain's
## sign convention. PEN_WEDGE_SIGN is the remaining freedom, and +1 is what
## makes +yaw RAISE heading_rad -- the raw hemisphere drive on this pack ran
## the other way (-2.63 rad), which is the sign this fixes.
const PEN_WEDGE_GAIN := 60.0
const PEN_WEDGE_LEAD := 2
const PEN_WEDGE_SIGN := 1
## The per-wedge path (real FlyWire pack) turns the real pack ~1.5x the
## commanded angle (measured on tests/test_connectome_realpack.gd: +0.25 rad/s
## for 4s -> +1.53 rad instead of +1.00; +0.5 rad/s for 4s -> +3.05 rad instead
## of +2.00), because the wedge-vs-wedge push is a WINNER-TAKE-ALL snap, not a
## proportional drive: at any PEN_WEDGE_GAIN above a threshold near 11 the bump
## jumps PEN_WEDGE_LEAD wedges and stops, so most of [0.11, 1.0] on this scale
## is a flat plateau that does not move d_heading at all. Only inside a narrow
## band near the snap threshold does the push land a FRACTION of that jump,
## which is what lets this constant hit a d_heading between whole multiples of
## PEN_WEDGE_LEAD's 45-degree-per-wedge step. 0.1069 was found by sweeping
## tests/test_connectome_realpack.gd in that band; it lands the LOW leg
## (+0.25 rad/s x 4s) at +1.02 rad (2% over the 1.00 want) but the other leg
## (+0.5 rad/s x 4s) only reaches +1.59 rad (20% under the 2.00 want) --
## the two legs' snap thresholds do not coincide, so no single scale on this
## amplitude lands both within +-15% at once; this is the closest found.
## Applied to the per-wedge push only, so the hemisphere fallback used by the
## toy pack (tools/ffbrain_toy_pack.py, tuned against PEN_WEDGE_GAIN/LEAD/SIGN
## unscaled) is unaffected.
const PEN_WEDGE_RATE_SCALE := 0.1069
## Mean giant-fibre rate that counts as an escape, and how long one escape owns
## the latch before another may fire.
const GF_THRESH := 2.0
const STARTLE_LATCH_MS := 300
## Mean l-LNv + s-LNv rate that reads as full PDF.
const PDF_SCALE := 2.0
## How many Kenyon cells are called active, matching the sketch's sparsity.
const KC_SPARSITY := 16

## B1 -- THE CELLS' OWN STEP. The cells are leaky units that live on tau_ms
## (20 ms on the FlyWire pack); the pack names the step they are integrated at
## (config.json dt_ms, 16 ms). One step of 1000 ms against a 20 ms cell is
## dt/tau = 50: the explicit step overshoots, the potentials hit the clamp and
## the giant fibre crosses its threshold -- a false startle every tick (found
## 2026-10-03). So the time handed in is stepped in steps of the cells' own
## size, and the remainder is carried to the next tick: the time the cells
## live through equals the time that passed, within one cell step.
## Used when the pack's config.json names no dt_ms: the reference loader's own
## default (FlyConnectomeRef.dt_ms_default), and said so in cell_clock().why.
const DEFAULT_CELL_STEP_MS := 16.0
## A gap longer than this in one tick (the app was not running, the phone
## slept) is not stepped through: the cells are stepped through this much of
## it, and the rest is counted as skipped, with its reason, never hidden.
const MAX_CATCHUP_MS := 3000
## The compute one tick may spend stepping the cells (half of the app's 1 s
## tick), measured on the one clock. Steps past it are left owed (carried) to
## the next tick, each interval with its own sample (see advance); owed time
## past MAX_CATCHUP_MS is stale and skipped, oldest first, aloud: the script
## brain cannot keep up (the native step is step B2). On this build computer
## the script brain spends ~340 ms per second of the 2078-cell pack.
const STEP_BUDGET_US := 500_000

## FlyBrain's own constant, not a copy, so a caller that reaches for either
## finds the same thing on both tiers. Indexed by WEDGE through the one Gray
## ring table (B6), so dominant_wedge() below names what the radar prints.
const TRIGRAM_NAMES: Array[String] = FlyBrainScript.TRIGRAM_NAMES
const SENSE_COUNT := 16
## ONE TABLE, BOTH TIERS: the connectome tier never keeps a valence of its
## own, so N10 step 1's `skill_recognized` / `skill_taught` land here the
## moment FlyBrain.REWARDS grows them, and reward_event() below is the same
## door with the same arity as the sketch tier's.
const REWARDS := FlyBrainScript.REWARDS
const SLOT_COMPOUND_EYE := 0
const SLOT_ANTENNA := 8
const SLOT_WORDS := 11
const SLOT_PHEROMONE := 14
const SLOT_OCELLI := 15
const BUS_ORGANS := FlyBrainScript.BUS_ORGANS
const OPTIC_DRIFT_MAX_RAD_PER_SEC: float = 0.2

## THE SENSE GROUPS, exactly the role tags the manifest must carry.
const SENSORY_ROLES := [
	"sensory_pen_l", "sensory_pen_r",
	"sensory_epg_w0", "sensory_epg_w1", "sensory_epg_w2", "sensory_epg_w3",
	"sensory_epg_w4", "sensory_epg_w5", "sensory_epg_w6", "sensory_epg_w7",
	"sensory_fb0", "sensory_fb1", "sensory_fb2", "sensory_fb3",
	"sensory_fb4", "sensory_fb5", "sensory_fb6", "sensory_fb7",
	"sensory_lplc2", "sensory_gf", "sensory_ppl1", "sensory_pam",
	"sensory_lnv", "sensory_kc_a", "sensory_kc_b",
]
const READOUT_ROLES := [
	"readout_epg_w0", "readout_epg_w1", "readout_epg_w2", "readout_epg_w3",
	"readout_epg_w4", "readout_epg_w5", "readout_epg_w6", "readout_epg_w7",
	"readout_gf", "readout_slnv", "readout_llnv",
	"readout_mbon_approach", "readout_mbon_avoid",
	"readout_pam", "readout_ppl1", "readout_kc",
]

# -- the composed sketch, for the router, the eye and the clock's names -------

var _sketch: RefCounted = null

## The five names Character keeps as windows onto the brain. They point at the
## composed instance, so `character.central_complex.set_target_heading()` keeps
## working and `character.optic_lobe` is the lobe this tier actually steps.
var central_complex: RefCounted:
	get:
		return _sketch.central_complex if _sketch != null else null
var mushroom_body: RefCounted:
	get:
		return _sketch.mushroom_body if _sketch != null else null
var giant_fiber: RefCounted:
	get:
		return _sketch.giant_fiber if _sketch != null else null
var circadian_clock: RefCounted:
	get:
		return _sketch.circadian_clock if _sketch != null else null
var optic_lobe: RefCounted:
	get:
		return _sketch.optic_lobe if _sketch != null else null

## Mirrors of FlyBrain's own public state.
var last_senses: PackedFloat32Array = PackedFloat32Array()
var peers: int = 0
var bus: RefCounted:
	get:
		return _sketch.bus if _sketch != null else null
var routed: int:
	get:
		return int(_sketch.routed) if _sketch != null else 0
## B3 -- this phone's day-phase offset, handed in by the host; lives on the
## composed FlyBrain, whose `bus_hour()` spends it.
var clock_offset_h: float:
	get:
		return float(_sketch.clock_offset_h) if _sketch != null else 0.0
	set(v):
		if _sketch != null:
			_sketch.clock_offset_h = v
## Test seam for the wall hour; lives on the composed FlyBrain too.
var wall_hour_fn: Callable:
	get:
		return _sketch.wall_hour_fn if _sketch != null else Callable()
	set(v):
		if _sketch != null:
			_sketch.wall_hour_fn = v

# -- the connectome itself ----------------------------------------------------

var net: RefCounted = null                       ## FlyConnectomeRef, or null on native
var native: Object = null                        ## the IxMnn singleton, when it is driving
var pack_dir: String = ""
var n: int = 0
var why: String = "unloaded"

## role -> the neuron indices carrying it.
var roles: Dictionary = {}

var _input: PackedFloat32Array = PackedFloat32Array()
var _rates: PackedFloat32Array = PackedFloat32Array()

## The fused bearing (fuse_bearing), radians clockwise from north, or NAN.
var bearing_rad: float = NAN
## The original's compass pull (FlyBrain.feed: 1 - e^(-dt * 0.5)).
const BEARING_PULL_S: float = 2.0

## THE READ-OUT STATE, recomputed every step and read by state().
var _heading_rad: float = 0.0
var _coherence: float = 0.0
var _activity: PackedFloat32Array = PackedFloat32Array()
var _startle: float = 0.0
var _is_startled: bool = false
var _latch_ms: int = 0
var _pdf: float = 0.5
var _valence: float = 0.0
var _kc_active: PackedInt32Array = PackedInt32Array()

## KC -> the six needs. The only plastic thing in this tier, under the sketch
## mushroom body's rule and its learning rate.
var _kc_w: PackedFloat32Array = PackedFloat32Array()
var _kc_count: int = 0
var learning_rate: float = 0.05

## The ring's gain-control state (see EPG_TARGET_FRAC above).
var _epg_tonic: float = 0.0
var _epg_gain: float = 1.0
var _epg_mean: float = 0.0

## B1 -- THE CELL CLOCK (see DEFAULT_CELL_STEP_MS). Microseconds, integers:
## passed = lived + skipped + owed, exactly, on every tick.
var cell_step_ms: float = DEFAULT_CELL_STEP_MS
var _cell_step_us: int = int(DEFAULT_CELL_STEP_MS * 1000.0)
var _cell_step_why: String = "no pack loaded"
var _passed_us: int = 0
var _lived_us: int = 0
var _skipped_us: int = 0
var _owed_us: int = 0
## The owed time, each interval with its own sample, oldest first:
## [{sample, us (still owed), stepped (steps started in it)}]. Sums to _owed_us.
var _owed: Array = []
## An eye frame whose interval a step swallowed whole, for the next step.
var _carried_eye: Variant = null
## Time the clock went back (handed in negative): not passed, not lived.
var _went_back_us: int = 0
var _back_events: int = 0
var _cell_steps: int = 0
var _skip_events: int = 0
var _skip_why: String = ""
var _skip_kind: String = ""

## Senses FlyBrain's sixteen slots have no room for, captured on the way past.
var _touch: float = 0.0
var _wificsi: float = 0.0
var _looming_override: float = 0.0


func _init() -> void:
	_sketch = FlyBrainScript.new()
	last_senses.resize(SENSE_COUNT)
	last_senses.fill(0.0)
	_activity.resize(8)
	_activity.fill(0.0)
	learning_rate = float(FlyMushroomBodyScript.new().learning_rate)
	_sketch.circadian_clock.update(12.0)
	_load()


# ========================= TIER RESOLUTION ==================================

## WHY THIS TIER CANNOT RUN, or "" when it can. Pure and static, so Character
## can ask before it builds anything, and app.gd can print the answer.
##   ""              a pack is on disk (and, on Android, a plugin to match)
##   "weights:<dir>" there is no pack
static func why_unavailable() -> String:
	if held != "":
		return "held:%s" % held
	var dir: String = resolve_pack_dir()
	if dir != "" and FileAccess.file_exists(dir.path_join(WEIGHTS_FILE)):
		return ""
	return "weights:%s" % PACK_DIR_NAME


## (st2) THE START-UP HOLD. While not "", why_unavailable() answers
## "held:<it>", so a Character built meanwhile comes up on the sketch tier at
## once and reads nothing from disk; the app sets it around the ring it builds
## before its first frame, and adopt() brings the connectome in after.
static var held: String = ""


## (st2) THE CONNECTOME TAKES OVER a Character built on the sketch tier (the
## start-up hold): a pack that resolves and loads replaces its fly brain, the
## startle wired as Character wires it, and its tier reads "real". Returns ""
## when it took over (or the connectome was already there), else why not; the
## Character stays on the sketch tier then, its why says so.
static func adopt(character: Object) -> String:
	if character == null:
		return "no character"
	var current: Variant = character.get("fly_brain")
	if current is FlyConnectome:
		return ""
	var why_not: String = why_unavailable()
	if why_not != "":
		character.set("_ffbrain_why", why_not)
		return why_not
	var real: FlyConnectome = FlyConnectome.new()
	if not real.is_loaded():
		why_not = "load-failed:%s" % real.load_error()
		character.set("_ffbrain_why", why_not)
		return why_not
	var on_startle: Callable = Callable(character, "_on_giant_fiber_startled")
	if current != null and (current as Object).has_signal("startled") and (current as Object).is_connected("startled", on_startle):
		(current as Object).disconnect("startled", on_startle)
	character.set("fly_brain", real)
	character.set("_ffbrain_why", "")
	real.startled.connect(on_startle)
	return ""


## (st2) THE NATIVE LOAD OFF THE MAIN THREAD. Starts IxMnn.ffbrain_load_async
## on the plugin's ffbrain thread for the pack that resolves; true when it
## started. False (nothing started): no pack, no native op, or a plugin without
## the async door (null back), and adopt() then loads in the call as before.
## Once it is loaded, the brain adopt() builds asks ffbrain_load for the same
## dir and the plugin answers at once without reading it again.
static func native_load_begin() -> bool:
	if why_unavailable() != "":
		return false
	return native_load_begin_on(resolve_native(), ProjectSettings.globalize_path(resolve_pack_dir()))


## (st3) The same on a given plugin (a test hands a stand-in). A JNI plugin
## may hand a Kotlin Boolean back as an int: every answer goes through truthy().
static func native_load_begin_on(ix: Object, dir: String) -> bool:
	if ix == null:
		return false
	return truthy(ix.call("ffbrain_load_async", dir))


## (st2) The async load is still running on the plugin's thread.
static func native_load_pending() -> bool:
	return native_load_pending_on(resolve_native())


static func native_load_pending_on(ix: Object) -> bool:
	if ix == null:
		return false
	var state: Variant = ix.call("ffbrain_load_state")
	return state is String and String(state) == "loading"


## (st3) A plugin's answer as a bool, whatever type the bridge handed back:
## null -> false, bool as is, a number -> != 0, a String -> "true" or "1".
static func truthy(v: Variant) -> bool:
	match typeof(v):
		TYPE_BOOL:
			return v
		TYPE_INT, TYPE_FLOAT:
			return v != 0
		TYPE_STRING, TYPE_STRING_NAME:
			return String(v).to_lower() in ["true", "1"]
	return false


## An explicit override wins; otherwise the app's installed bundle wins.
## External models are a fallback only when no installed bundle exists, so
## an older pack in the same named external folder cannot shadow an update.
## "" when none of them does.
static func resolve_pack_dir() -> String:
	var candidates: Array[String] = []
	if override_pack_dir != "":
		candidates.append(override_pack_dir)
	candidates.append(bundled_install_dir())
	var models_dir: String = external_models_dir if external_models_dir != "" else "user://models"
	candidates.append(models_dir.path_join(PACK_DIR_NAME))
	candidates.append("user://models".path_join(PACK_DIR_NAME))
	for c in candidates:
		if FileAccess.file_exists(c.path_join(WEIGHTS_FILE)):
			return c
	return ""


## Where the pack inside the app is installed.
static func bundled_install_dir() -> String:
	return bundled_install_root.path_join(PACK_DIR_NAME)


## Beside bundled_install_dir() while a pack is replaced: the copy being written
## and checked, and the old pack moved aside until the new one is in place.
const PART_SUFFIX := ".part"
const OLD_SUFFIX := ".old"
## (st2) THE INSTALL STAMP, written beside an installed pack once every file
## was checked against its sha256: the pack's name, the sha256 of its
## SHA256SUMS text and each listed file's size. A later start whose stamp
## matches (same sums, every file there at its size) hashes nothing; a
## truncated or missing file, or a new pack inside the app, misses it and the
## files are hashed (and copied) as before.
const STAMP_FILE := ".install_stamp"
## Files hashed by the installer since launch (a test reads it).
static var hashed_files: int = 0


## FIRST LAUNCH: copy the pack inside the app (src_dir, handed in by the shell) to
## bundled_install_dir(), once. The app calls it before it builds the ring, so a
## fresh install with no network runs the brain from the pack it shipped with.
## Idempotent: when the installed SHA256SUMS equals the bundled one and every
## installed file still has its listed sha256, nothing is copied. Otherwise the
## listed files are written to "<dir>.part", each checked against SHA256SUMS,
## and only then swapped in, so a killed copy never leaves a half pack that
## resolves. Reads nothing from the network.
## THE SWAP KEEPS THE OLD PACK UNTIL THE NEW ONE IS IN PLACE: the old pack is
## moved aside to "<dir>.old", the checked copy is moved in, and only then is the
## old one deleted; when the move in fails, the old pack is put back. A process
## killed at any point leaves a whole pack on disk (in place, or aside beside a
## checked copy), and the next start finishes or undoes the swap
## (recover_bundled_install, run first here).
## `at_step` is a test's way in (tests/integration/test_pack_swap.gd): it is
## called with the name of each point -- "part" (one file of the copy written),
## "verified" (the copy whole and checked, nothing swapped yet), "aside" (the
## old pack moved aside, the new one not yet in), "in" (the new pack in place,
## the old one not yet deleted) -- and returning true stops the installer right
## there, leaving the disk as a killed process would. The app passes none.
## {ok, copied, dir, why, recovered}: why is "" on success, else what stopped
## it; recovered is what the start-up recovery did ("" when nothing was half done).
static func install_bundled_pack(src_dir: String, at_step: Callable = Callable()) -> Dictionary:
	var dst: String = bundled_install_dir()
	var recovered: String = recover_bundled_install(src_dir)
	if recovered != "":
		print("hexy ffbrain: the last pack install was cut short -- %s" % recovered)
	var r: Dictionary = _install_bundled(src_dir, dst, at_step)
	r["recovered"] = recovered
	return r


static func _install_bundled(src_dir: String, dst: String, at_step: Callable) -> Dictionary:
	var src_sums: String = src_dir.path_join(SUMS_FILE)
	if not FileAccess.file_exists(src_sums):
		return {"ok": false, "copied": false, "dir": dst, "why": "no pack inside the app (%s)" % src_sums}
	var sums_text: String = FileAccess.get_file_as_string(src_sums)
	var listed: Array = _listed(sums_text)
	if listed.is_empty() or not _has_weights(listed):
		return {"ok": false, "copied": false, "dir": dst, "why": "the pack inside the app lists no weights in %s" % src_sums}
	if _stamp_matches(dst, sums_text, listed):
		return {"ok": true, "copied": false, "dir": dst, "why": "", "stamped": true}
	if _installed_matches(dst, sums_text, listed):
		_write_stamp(dst, sums_text, listed)
		return {"ok": true, "copied": false, "dir": dst, "why": ""}
	var part: String = dst + PART_SUFFIX
	_remove_dir(part)
	var mk: int = DirAccess.make_dir_recursive_absolute(part)
	if mk != OK:
		return {"ok": false, "copied": false, "dir": dst, "why": "cannot make %s (error %d)" % [part, mk]}
	for item in listed:
		var fname: String = String(item[1])
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(src_dir.path_join(fname))
		var w := FileAccess.open(part.path_join(fname), FileAccess.WRITE)
		if w == null:
			_remove_dir(part)
			return {"ok": false, "copied": false, "dir": dst, "why": "cannot write %s (error %d)" % [part.path_join(fname), FileAccess.get_open_error()]}
		w.store_buffer(bytes)
		w.close()
		hashed_files += 1
		if FileAccess.get_sha256(part.path_join(fname)) != String(item[0]):
			_remove_dir(part)
			return {"ok": false, "copied": false, "dir": dst, "why": "%s copied with the wrong sha256" % fname}
		if _stop_at(at_step, "part"):
			return _stopped(dst, "part")
	var s := FileAccess.open(part.path_join(SUMS_FILE), FileAccess.WRITE)
	if s == null:
		_remove_dir(part)
		return {"ok": false, "copied": false, "dir": dst, "why": "cannot write %s" % part.path_join(SUMS_FILE)}
	s.store_string(sums_text)
	s.close()
	_write_stamp(part, sums_text, listed)
	if _stop_at(at_step, "verified"):
		return _stopped(dst, "verified")
	# THE SWAP. The old pack stays on disk until the new one is in place.
	var old: String = dst + OLD_SUFFIX
	var had_old: bool = _dir_exists(dst)
	if had_old:
		# recovery left no old pack beside one in place; anything there is not a pack
		_remove_dir(old)
		var aside: int = _move(dst, old)
		if aside != OK:
			_remove_dir(part)
			return {"ok": false, "copied": false, "dir": dst,
				"why": "cannot move the installed pack aside to %s (error %d); it stays in place" % [old, aside]}
		if _stop_at(at_step, "aside"):
			return _stopped(dst, "aside")
	var mv: int = _move(part, dst)
	if mv != OK:
		var said: String = "there was no pack in place"
		if had_old:
			var back: int = _move(old, dst)
			said = "the old pack is back in place" if back == OK \
				else "the old pack stays at %s for the next start to put back (error %d)" % [old, back]
		_remove_dir(part)
		return {"ok": false, "copied": false, "dir": dst, "why": "cannot move %s into place (error %d); %s" % [part, mv, said]}
	if _stop_at(at_step, "in"):
		return _stopped(dst, "in")
	if had_old:
		_remove_dir(old)
	return {"ok": true, "copied": true, "dir": dst, "why": ""}


## START-UP RECOVERY: finish or undo a pack swap a killed process left half
## done, before anything resolves the pack (install_bundled_pack runs it first).
##   no pack in place, the copy beside it whole and checked against the pack
##     inside the app (src_dir's SHA256SUMS)    -> the copy is moved in;
##   no pack in place, the old one moved aside  -> the old one is put back;
##   a pack in place                            -> whatever is left beside it
##     (a copy never swapped in, an old pack half deleted) is removed.
## A copy that could not be moved in is removed too: it never resolved, and the
## install writes it again. Returns what it did, "" when nothing was half done.
static func recover_bundled_install(src_dir: String) -> String:
	var dst: String = bundled_install_dir()
	var part: String = dst + PART_SUFFIX
	var old: String = dst + OLD_SUFFIX
	var did: PackedStringArray = PackedStringArray()
	if not _dir_exists(dst) and (_dir_exists(part) or _dir_exists(old)):
		var sums_path: String = src_dir.path_join(SUMS_FILE)
		var sums_text: String = FileAccess.get_file_as_string(sums_path) if FileAccess.file_exists(sums_path) else ""
		var listed: Array = _listed(sums_text)
		var whole_copy: bool = _dir_exists(part) and not listed.is_empty() and _has_weights(listed) \
			and _installed_matches(part, sums_text, listed)
		if whole_copy and _move(part, dst) == OK:
			did.append("the checked copy is moved into place (%s)" % dst)
		elif _dir_exists(old):
			var back: int = _move(old, dst)
			did.append("the old pack is put back in place (%s)" % dst if back == OK
				else "the old pack could not be put back (error %d); it stays at %s" % [back, old])
	if _dir_exists(dst) and _dir_exists(old):
		_remove_dir(old)
		did.append("the old pack left beside the new one is removed")
	if _dir_exists(part):
		_remove_dir(part)
		did.append("the copy left unfinished is removed")
	return "; ".join(did)


static func _stop_at(at_step: Callable, step: String) -> bool:
	return at_step.is_valid() and bool(at_step.call(step))


static func _stopped(dst: String, step: String) -> Dictionary:
	return {"ok": false, "copied": false, "dir": dst, "why": "stopped at '%s' (as a killed process would)" % step}


static func _dir_exists(dir: String) -> bool:
	return DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dir))


static func _move(from: String, to: String) -> int:
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(from), ProjectSettings.globalize_path(to))


## SHA256SUMS lines -> [[sha256, file], ...]; a malformed line empties it.
static func _listed(sums_text: String) -> Array:
	var out: Array = []
	for line in sums_text.split("\n", false):
		var parts: PackedStringArray = line.split("  ", false)
		if parts.size() != 2 or parts[0].length() != 64 or parts[1].contains("/") or parts[1].contains(".."):
			return []
		out.append([parts[0], parts[1]])
	return out


static func _has_weights(listed: Array) -> bool:
	for item in listed:
		if String(item[1]) == WEIGHTS_FILE:
			return true
	return false


static func _installed_matches(dir: String, sums_text: String, listed: Array) -> bool:
	if not FileAccess.file_exists(dir.path_join(SUMS_FILE)):
		return false
	if FileAccess.get_file_as_string(dir.path_join(SUMS_FILE)) != sums_text:
		return false
	for item in listed:
		hashed_files += 1
		if FileAccess.get_sha256(dir.path_join(String(item[1]))) != String(item[0]):
			return false
	return true


## (st2) The stamp's text for these sums and the files now in `dir`.
static func _stamp_text(dir: String, sums_text: String, listed: Array) -> String:
	var sizes: Dictionary = {}
	for item in listed:
		var f := FileAccess.open(dir.path_join(String(item[1])), FileAccess.READ)
		sizes[String(item[1])] = f.get_length() if f != null else -1
	return JSON.stringify({"pack": PACK_DIR_NAME, "sums_sha256": sums_text.sha256_text(), "sizes": sizes}, "", true)


static func _write_stamp(dir: String, sums_text: String, listed: Array) -> void:
	var f := FileAccess.open(dir.path_join(STAMP_FILE), FileAccess.WRITE)
	if f != null:
		f.store_string(_stamp_text(dir, sums_text, listed))
		f.close()


## (st2) The installed pack is the one these sums list, by its stamp: the
## SHA256SUMS beside it the same text, and every file there at its stamped size.
static func _stamp_matches(dir: String, sums_text: String, listed: Array) -> bool:
	var stamp_path: String = dir.path_join(STAMP_FILE)
	if not FileAccess.file_exists(stamp_path) or not FileAccess.file_exists(dir.path_join(SUMS_FILE)):
		return false
	if FileAccess.get_file_as_string(dir.path_join(SUMS_FILE)) != sums_text:
		return false
	var want: String = FileAccess.get_file_as_string(stamp_path)
	for item in listed:
		if not FileAccess.file_exists(dir.path_join(String(item[1]))):
			return false
	return want == _stamp_text(dir, sums_text, listed)


## Remove a flat pack directory (files only, then the directory).
static func _remove_dir(dir: String) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(f)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))


## The reason the last resolve_native_ex() call did not return a native op:
## "no-android", "no-singleton", "no-method" or "version:<v>". "" on success.
## Set only by resolve_native_ex(); resolve_native() leaves it as a side effect.
static var last_native_reason: String = ""

## The native op, when this phone has the exact canonical IxMnn runtime. null
## everywhere else, which is the reference path.
static func resolve_native() -> Object:
	return resolve_native_ex().get("native")


## Same resolution, plus the reason it failed. Kept separate from
## resolve_native() so that call's public signature (Object, no args) never
## has to change; tests that only need the op keep using resolve_native().
static func resolve_native_ex() -> Dictionary:
	if OS.get_name() != "Android":
		last_native_reason = "no-android"
		return {"native": null, "reason": last_native_reason}
	if not Engine.has_singleton("IxMnn"):
		last_native_reason = "no-singleton"
		return {"native": null, "reason": last_native_reason}
	var ix: Object = Engine.get_singleton("IxMnn")
	# NO has_method FENCE HERE. A JNISingleton answers has_method FALSE for
	# every @UsedByGodot method it owns, so a fence over ffbrain_step/
	# ffbrain_load fired on every real phone and sent the device down the
	# GDScript fallback while blaming a stale aar that was fine. The version
	# handshake below is the only gate — see scripts/seam.gd and the same
	# call in scripts/brain/mnn_runtime.gd.
	var resolved := validate_native_candidate(ix)
	last_native_reason = String(resolved["reason"])
	return resolved


## The version half of native resolution, split out so headless tests exercise
## the same comparison without pretending to register an Android singleton.
## Method probes remain intentionally absent: Godot JNISingleton reports false
## for @UsedByGodot methods even when the /8 surface owns them.
static func validate_native_candidate(ix: Object) -> Dictionary:
	if ix == null:
		return {"native": null, "reason": "no-method"}
	var got_version := _version_of(ix)
	if got_version != REQUIRED_PLUGIN_VERSION:
		return {"native": null, "reason": "version:%s" % got_version}
	return {"native": ix, "reason": ""}


## A ring of the last 60 native ffbrain_step timings (microseconds), and
## whether the once-per-60 p95 trace has fired yet for this instance.
var _step_times_us: PackedInt64Array = PackedInt64Array()
var _step_p95_printed: bool = false


func _load() -> void:
	pack_dir = resolve_pack_dir()
	if pack_dir == "":
		why = why_unavailable()
		print("hexy ffbrain: tier=sketch native=false n=0 pack= why=%s" % why)
		return
	var resolved: Dictionary = resolve_native_ex()
	var ix: Object = resolved.get("native")
	var reason: String = String(resolved.get("reason", ""))
	if ix != null and truthy(ix.call("ffbrain_load", ProjectSettings.globalize_path(pack_dir))):
		native = ix
		why = ""
	else:
		if ix != null:
			reason = "load-false"
		var ref: RefCounted = FlyConnectomeRefScript.new()
		if not ref.load_from_pack(pack_dir):
			why = "weights:%s" % String(ref.load_error)
			print("hexy ffbrain: tier=sketch native=false n=0 pack=%s why=%s" % [pack_dir, why])
			return
		net = ref
		n = int(ref.n)
		why = ""
	_read_manifest()
	_read_cell_step()
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(pack_dir.path_join("config.json")))
	if cfg is Dictionary:
		heading_drive = (cfg as Dictionary).get("heading_drive", {})
	if n <= 0:
		n = _highest_role_index() + 1
	_input.resize(n)
	_input.fill(0.0)
	_rates.resize(n)
	_rates.fill(0.0)
	line_readout.observe(_rates, roles, 0.0)
	_kc_count = _role("readout_kc").size()
	_kc_w.resize(_kc_count * 6)
	_kc_w.fill(0.0)
	var native_ok: bool = native != null
	print("hexy ffbrain: tier=real native=%s n=%d pack=%s why=%s" %
		[str(native_ok).to_lower(), n, pack_dir, reason if not native_ok else ""])


## THE CELLS' STEP, from the pack: config.json dt_ms (the reference loader
## read the same key), never longer than the shortest cell tau the reference
## net holds -- a step longer than a cell's life is the overshoot this exists
## to stop.
func _read_cell_step() -> void:
	var step: float = DEFAULT_CELL_STEP_MS
	_cell_step_why = "config.json names no dt_ms: the reference default %.0f ms" % DEFAULT_CELL_STEP_MS
	var path: String = pack_dir.path_join("config.json")
	if FileAccess.file_exists(path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if parsed is Dictionary and float((parsed as Dictionary).get("dt_ms", 0.0)) > 0.0:
			step = float((parsed as Dictionary)["dt_ms"])
			_cell_step_why = "the pack's config.json dt_ms"
	if net != null and net.tau_ms.size() > 0:
		var shortest: float = INF
		for t in net.tau_ms:
			shortest = minf(shortest, float(t))
		if step > shortest:
			step = shortest
			_cell_step_why = "the shortest cell tau (%.1f ms), shorter than the pack's dt_ms" % shortest
	set_cell_step_ms(step, _cell_step_why)


## Set the cells' step (ms). Integer microseconds underneath, so the time
## accounting is exact.
func set_cell_step_ms(step_ms: float, why_step: String = "set") -> void:
	cell_step_ms = maxf(step_ms, 0.001)
	_cell_step_us = maxi(int(round(cell_step_ms * 1000.0)), 1)
	_cell_step_why = why_step


## THE CELL CLOCK, read-only: what the cells have lived through against what
## passed. passed_ms = lived_ms + skipped_ms + owed_ms.
func cell_clock() -> Dictionary:
	return {
		"step_ms": cell_step_ms, "step_from": _cell_step_why, "steps": _cell_steps,
		"passed_ms": float(_passed_us) / 1000.0, "lived_ms": float(_lived_us) / 1000.0,
		"skipped_ms": float(_skipped_us) / 1000.0, "owed_ms": float(_owed_us) / 1000.0,
		"skip_events": _skip_events, "skip_why": _skip_why if _skip_why != "" else null,
		"owed_intervals": _owed.size(),
		"went_back_ms": float(_went_back_us) / 1000.0, "back_events": _back_events,
	}


## manifest.json is an array of {id, type, region, role[]}. Anything malformed
## is skipped rather than fatal: a missing role means that read-out falls back
## to the sketch, which is the whole point of the fallbacks below.
func _read_manifest() -> void:
	roles = {}
	var path: String = pack_dir.path_join(MANIFEST_FILE)
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_ARRAY:
		return
	for entry in (parsed as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var e: Dictionary = entry
		var id: int = int(e.get("id", -1))
		if id < 0:
			continue
		var tags: Variant = e.get("role", [])
		if typeof(tags) != TYPE_ARRAY:
			continue
		for tag in (tags as Array):
			var key: String = String(tag)
			if not roles.has(key):
				roles[key] = PackedInt32Array()
			var arr: PackedInt32Array = roles[key]
			arr.append(id)
			roles[key] = arr


func _highest_role_index() -> int:
	var hi: int = -1
	for key in roles:
		for idx in (roles[key] as PackedInt32Array):
			hi = maxi(hi, int(idx))
	return hi


func _role(name: String) -> PackedInt32Array:
	return roles.get(name, PackedInt32Array()) as PackedInt32Array


func available() -> bool:
	return why == "" and (net != null or native != null)


## True only when a network with neurons actually loaded, native or reference.
## A pack on disk that failed to parse is NOT loaded; Character checks this.
func is_loaded() -> bool:
	return available() and n > 0


## Why is_loaded() is false, or "" when it is true.
func load_error() -> String:
	if is_loaded():
		return ""
	return why if why != "" else "n=0"


func tier() -> String:
	return "real" if available() else "sketch"


# ========================= THE SAME DOOR AS FlyBrain ========================

## Something happened. Same table, same arity, same return as FlyBrain's.
func reward_event(kind: String) -> float:
	if not REWARDS.has(kind):
		return 0.0
	var valence: float = float(REWARDS[kind])
	learn(valence)
	return valence


## ONE SAMPLE, ONE STEP. Every key optional, exactly as on the sketch tier.
func feed(sample: Dictionary, dt_sec: float) -> void:
	var dt: float = maxf(dt_sec, 0.0001)

	# 0. The eye. An image filter, not a connectome region: the lobe runs first
	#    because LPLC2's injection below is its startle_drive.
	if _sketch.optic_lobe != null:
		_sketch.optic_lobe.step(dt, sample.get("eye", null))

	# 1. The clock, for the phase NAMES; its pdf is only the fallback.
	if sample.has("solar_hour"):
		_sketch.circadian_clock.update(float(sample["solar_hour"]))

	peers = int(sample.get("peers", peers))
	var senses: Variant = sample.get("senses", null)
	if senses != null:
		for i in range(SENSE_COUNT):
			last_senses[i] = float(senses[i]) if i < senses.size() else 0.0

	# 2. The senses, into neuron groups.
	_build_input(sample)

	# 3. One step of the connectome, and nothing else steps.
	if native != null:
		var _t0: int = Clock.now_us()
		_rates = _to_f32(native.call("ffbrain_step", _input, dt * 1000.0))
		_record_step_time(Clock.now_us() - _t0)
	elif net != null:
		_rates = net.step(_input, dt * 1000.0)
	else:
		return

	# 4. The read-outs.
	_read_out(int(dt * 1000.0))
	line_readout.observe(_rates, roles, dt * 1000.0)

	# 5. The compass bump is the heading the rest of the app asks the central
	#    complex for, so the composed one is told where this tier put it. That
	#    keeps target_alignment() and the head dial reading the SAME angle the
	#    connectome computed, instead of a second heading beside it.
	if _sketch.central_complex != null:
		_sketch.central_complex.current_heading = fposmod(_heading_rad, TAU)


## Once per 60 native steps, print step_p95 in ms so a device log carries a
## cheap sense of whether the native op is keeping up, without a per-frame line.
func _record_step_time(us: int) -> void:
	_step_times_us.append(us)
	if _step_times_us.size() < 60:
		return
	var sorted: PackedInt64Array = _step_times_us.duplicate()
	sorted.sort()
	var p95_idx: int = clampi(int(ceil(0.95 * sorted.size())) - 1, 0, sorted.size() - 1)
	var p95_ms: float = float(sorted[p95_idx]) / 1000.0
	if not _step_p95_printed:
		print("hexy ffbrain: step_p95=%.2f native=true" % p95_ms)
		_step_p95_printed = true
	_step_times_us.clear()


func _build_input(sample: Dictionary) -> void:
	if _input.size() != n:
		_input.resize(n)
	_input.fill(0.0)
	var g: float = INJECT_GAIN

	var rg: float = _epg_gain if heading_drive.is_empty() else 1.0
	# Old fixture packs retain their calibrated drive. The B4 real pack has no
	# autonomous tonic: absent compass supplies no EPG current.
	if heading_drive.is_empty() and _epg_tonic != 0.0:
		for w in range(8):
			_inject("sensory_epg_w%d" % w, rg * _epg_tonic)
	var yaw: float = clampf(float(sample.get("gyro_yaw_rate", 0.0)) + optic_drift_rate(), -1.0, 1.0)
	_inject_yaw(yaw, g, rg)
	if sample.has("heading_deg"):
		var bearing: float = fposmod(deg_to_rad(float(sample["heading_deg"])), TAU)
		for w in range(8):
			var cosine: float = cos(float(w) * PI * 0.25 - bearing)
			var current: float = rg * g * COMPASS_WEIGHT * cosine
			if not heading_drive.is_empty():
				current = float(heading_drive.pedestal) + float(heading_drive.cosine) * cosine
			_inject("sensory_epg_w%d" % w, current)
	# Confirmed acts are currents into named cells, never writes to a level.
	var drives: Dictionary = sample.get("line_drives", {})
	for row: Dictionary in LinesScript.TABLE:
		if drives.has(row.key):
			_inject("sensory_line_" + String(row.key), float(drives[row.key]))

	# looming -> LPLC2. The eye's own drive, or an explicit one when a caller
	# hands the brain a looming scalar instead of a frame.
	var loom: float = 0.0
	if _sketch.optic_lobe != null:
		loom = float(_sketch.optic_lobe.startle_drive)
	loom = maxf(loom, maxf(_looming_override, float(sample.get("looming", 0.0))))
	if loom != 0.0:
		_inject("sensory_lplc2", g * clampf(loom, 0.0, 1.0))

	# a shock or a freefall -> the giant fibre's own current.
	var accel: Vector3 = sample.get("accel", Vector3(0.0, -9.81, 0.0))
	var shock: float = clampf(absf(accel.length() - 9.81) / 15.0, 0.0, 1.0)
	if sample.has("accel") and shock > 0.001:
		_inject("sensory_gf", g * shock)

	# No typed text, touch, hardware level or radio signal is a line input.


## THE SHIFT. Two ways in, and the pack decides which:
##
##   BY AZIMUTH, when the manifest carries `sensory_pen_l_w<k>` /
##   `sensory_pen_r_w<k>` (the FlyWire pack does). k is the wedge the bump is
##   standing in right now; a positive yaw excites the P-EN of wedge k+1 and
##   suppresses wedge k-1, on BOTH sides at once. Both sides, because then the
##   push is set by the azimuth we aim at instead of by the pack's own left/
##   right shift convention -- which on this pack ran backwards.
##
##   BY HEMISPHERE, when it does not (the toy pack). The original antisymmetric
##   drive into the two whole P-EN groups, unchanged, so the toy's tuned shift
##   gain still means what tools/ffbrain_toy_pack.py says it means.
func _inject_yaw(yaw: float, g: float, rg: float) -> void:
	if yaw == 0.0:
		return
	if _has_wedge_pen():
		var k: int = dominant_wedge()
		var off: int = PEN_WEDGE_LEAD * PEN_WEDGE_SIGN * (1 if yaw > 0.0 else -1)
		var ahead: int = ((k + off) % 8 + 8) % 8
		var behind: int = ((k - off) % 8 + 8) % 8
		var amount: float = rg * g * PEN_WEDGE_GAIN * absf(yaw) * PEN_WEDGE_RATE_SCALE
		_inject("sensory_pen_l_w%d" % ahead, amount)
		_inject("sensory_pen_r_w%d" % ahead, amount)
		_inject("sensory_pen_l_w%d" % behind, -amount)
		_inject("sensory_pen_r_w%d" % behind, -amount)
		return
	_inject("sensory_pen_l", -g * yaw)
	_inject("sensory_pen_r", g * yaw)


## True when the pack tags its P-EN cells by azimuth on both sides.
func _has_wedge_pen() -> bool:
	for w in range(8):
		if _role("sensory_pen_l_w%d" % w).is_empty() and _role("sensory_pen_r_w%d" % w).is_empty():
			return false
	return true


func _inject(role: String, amount: float) -> void:
	for idx in _role(role):
		if idx >= 0 and idx < _input.size():
			_input[idx] = _input[idx] + amount


## Half of a block, chosen by the bits of `mask`, so the same value always
## lights the same cells and a different value almost certainly does not.
func _spread(role: String, amount: float, mask: int) -> void:
	var group: PackedInt32Array = _role(role)
	for i in range(group.size()):
		if ((mask >> (i % 30)) & 1) == 1:
			var idx: int = group[i]
			if idx >= 0 and idx < _input.size():
				_input[idx] = _input[idx] + amount


func _read_out(dt_ms: int) -> void:
	# THE BUMP. Eight wedge means, a population vector over them, and the same
	# eight numbers normalised become Body.activity -- shape unchanged.
	var wedge: PackedFloat32Array = PackedFloat32Array()
	wedge.resize(8)
	var have_ring: bool = true
	var total: float = 0.0
	for w in range(8):
		var group: PackedInt32Array = _role("readout_epg_w%d" % w)
		if group.is_empty():
			have_ring = false
			break
		wedge[w] = _mean_of(group)
		total += wedge[w]
	if have_ring:
		_update_ring_gain(total / 8.0, dt_ms)
		# CONTRAST, NOT LEVEL. The population vector is taken over
		# `wedge[w] - min(wedge)`, not over the raw means, and coherence
		# divides by the sum of those contrasts. Why the minimum and not a
		# slow per-wedge EMA: an EMA baseline chases a bump that stands still,
		# so a held heading would fade to coherence 0 -- exactly the state the
		# ring exists to avoid. The minimum is stationary, costs nothing, and
		# is what removes the DC pedestal (5-8 against a clamp of 8 on the
		# FlyWire pack) that used to cap coherence near 0.09.
		# A perfectly flat ring has every contrast 0, so the sum is 0 and
		# coherence is 0 by the floor below -- never NaN.
		var base: float = wedge[0]
		for w in range(8):
			base = minf(base, wedge[w])
		var contrast: PackedFloat32Array = PackedFloat32Array()
		contrast.resize(8)
		var csum: float = 0.0
		for w in range(8):
			contrast[w] = maxf(wedge[w] - base, 0.0)
			csum += contrast[w]
		var x: float = 0.0
		var y: float = 0.0
		for w in range(8):
			var th: float = float(w) * PI * 0.25
			x += contrast[w] * cos(th)
			y += contrast[w] * sin(th)
		var vec: float = sqrt(x * x + y * y)
		_heading_rad = fposmod(atan2(y, x), TAU) if vec > 1e-6 else _heading_rad
		_coherence = clampf(vec / csum, 0.0, 1.0) if csum > 1e-6 else 0.0
		var peak: float = 0.0
		for w in range(8):
			peak = maxf(peak, contrast[w])
		for w in range(8):
			_activity[w] = (contrast[w] / peak) if peak > 1e-6 else 0.0
	elif _sketch.central_complex != null:
		_heading_rad = float(_sketch.central_complex.current_heading)
		_coherence = float(_sketch.central_complex.coherence())

	# THE ESCAPE. One crossing is one startle, and the latch is what makes it
	# one: 300 ms during which the giant fibre owns the signal.
	_latch_ms = maxi(_latch_ms - maxi(dt_ms, 0), 0)
	var gf: PackedInt32Array = _role("readout_gf")
	if not gf.is_empty():
		var gf_rate: float = _mean_of(gf)
		_startle = clampf(gf_rate / (GF_THRESH * 2.0), 0.0, 1.0)
		var over: bool = gf_rate > GF_THRESH
		if over and _latch_ms <= 0:
			_latch_ms = STARTLE_LATCH_MS
			_is_startled = true
			_on_startled(_startle, "looming")
		elif not over and _latch_ms <= 0:
			_is_startled = false
	elif _sketch.giant_fiber != null:
		_startle = float(_sketch.giant_fiber.startle_intensity)
		_is_startled = bool(_sketch.giant_fiber.is_startled)

	# THE DAY. The lateral neurons' own amplitude, and the clock's names.
	var slnv: PackedInt32Array = _role("readout_slnv")
	var llnv: PackedInt32Array = _role("readout_llnv")
	if not slnv.is_empty() or not llnv.is_empty():
		var amp: float = (_mean_of(slnv) + _mean_of(llnv)) * 0.5
		if amp > 1e-6:
			_pdf = clampf(amp / PDF_SCALE, 0.0, 1.0)
		else:
			_pdf = float(_sketch.circadian_clock.pdf_level)
	else:
		_pdf = float(_sketch.circadian_clock.pdf_level)

	# THE VALENCE. Approach minus avoid, plus whatever the plastic KC -> need
	# matrix has learnt to expect here.
	var app: PackedInt32Array = _role("readout_mbon_approach")
	var avo: PackedInt32Array = _role("readout_mbon_avoid")
	_valence = _mean_of(app) - _mean_of(avo) if not (app.is_empty() and avo.is_empty()) else 0.0

	# THE KENYON CODE. Top-16 by rate, same shape as the sketch's active_kcs.
	_kc_active = _top_k(_role("readout_kc"), KC_SPARSITY)


## THE ONE LOOP that keeps the ring lit and off the clamp, run once per step
## from the read-out with the mean EPG potential it just measured.
##
##   below EPG_WAKE_FRAC * V_CLAMP     the tonic rises (a bias-less pack is
##                                     woken; the FlyWire ring is silent from
##                                     cold and stays silent without this)
##   above it                          the tonic falls back toward 0, so a pack
##                                     that lights itself -- the toy -- runs at
##                                     tonic 0 and is not touched at all
##   above EPG_CEILING_FRAC * V_CLAMP  the wedge injection gain falls off
##                                     linearly to 0 at the clamp itself
func _update_ring_gain(mean_v: float, dt_ms: int) -> void:
	_epg_mean = mean_v
	var dt: float = maxf(float(dt_ms) * 0.001, 0.0001)
	var target: float = EPG_WAKE_FRAC * V_CLAMP
	var step: float = EPG_TONIC_RATE * dt
	if mean_v < target:
		_epg_tonic = minf(_epg_tonic + step, EPG_TONIC_MAX)
	else:
		_epg_tonic = maxf(_epg_tonic - step, 0.0)
	var ceiling: float = EPG_CEILING_FRAC * V_CLAMP
	if mean_v <= ceiling:
		_epg_gain = 1.0
	else:
		_epg_gain = clampf(1.0 - (mean_v - ceiling) / maxf(V_CLAMP - ceiling, 1e-6), 0.0, 1.0)


func _mean_of(group: PackedInt32Array) -> float:
	if group.is_empty():
		return 0.0
	var sum: float = 0.0
	for idx in group:
		if idx >= 0 and idx < _rates.size():
			sum += _rates[idx]
	return sum / float(group.size())


## The k strongest cells of a group, as POSITIONS IN THE GROUP (0..size-1), so
## the indices are the same small dense range the sketch's Kenyon cells use.
func _top_k(group: PackedInt32Array, k: int) -> PackedInt32Array:
	var scored: Array = []
	for i in range(group.size()):
		var idx: int = group[i]
		var rate: float = _rates[idx] if idx >= 0 and idx < _rates.size() else 0.0
		scored.append([rate, i])
	scored.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	var out: PackedInt32Array = PackedInt32Array()
	for i in range(mini(k, scored.size())):
		if float(scored[i][0]) <= 0.0:
			break
		out.append(int(scored[i][1]))
	return out


## The same Hebbian rule fly_mushroom_body.gd uses, over the only plastic thing
## in this tier: KC -> the six needs. The connectome's own weights never move.
func learn(reward: Variant) -> void:
	var rewards: Array = []
	if reward is Array or reward is PackedFloat32Array or reward is PackedFloat64Array:
		for x in reward:
			rewards.append(float(x))
	else:
		var scalar: float = float(reward)
		rewards = [scalar, scalar, scalar, scalar, scalar, scalar]
	if _kc_active.is_empty() or _kc_count <= 0:
		return
	for out in range(mini(6, rewards.size())):
		var rv: float = float(rewards[out])
		if rv == 0.0:
			continue
		var base: int = out * _kc_count
		for kc in _kc_active:
			var w: float = _kc_w[base + kc]
			_kc_w[base + kc] = clampf(w + learning_rate * rv, -1.0, 1.0)


func predict_habit_bias() -> Array[float]:
	var biases: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	if _kc_active.is_empty() or _kc_count <= 0:
		return biases
	var norm: float = 1.0 / float(_kc_active.size())
	for out in range(6):
		var base: int = out * _kc_count
		var sum_val: float = 0.0
		for kc in _kc_active:
			sum_val += _kc_w[base + kc]
		biases[out] = clampf(sum_val * norm, -1.0, 1.0)
	return biases


## The reward the mushroom body read off this tier's MBONs, for whoever owns
## the stage. FlyStage stays the sole writer of Body.stage; this is the number
## it is handed, the same way FlyBrain hands it one through reward_event().
func mbon_valence() -> float:
	return _valence


## The dopaminergic drive, PAM minus PPL1, for a needs coupling that wants it.
func dan_drive() -> float:
	return _mean_of(_role("readout_pam")) - _mean_of(_role("readout_ppl1"))


## KNOB 3 (N8 step 7): the living brain's DAN drive, mapped to the reward_gain
## `FlySkillMemory.teach()` takes: a stronger PAM/PPL1 signal is a bigger eta
## step at teach time. Pure and static so a headless test can pin it without a
## loaded pack -- `dan_drive()` is `readout_pam - readout_ppl1`, roughly in
## [-1, 1], and 0.0 (rest, no modulator drive) must map to 1.0 (the unscaled
## eta a lesson already used). The line is `gain = 1.0 + dan`, clamped to the
## contract's [0.25, 2.0]: a drive at -1 dulls the step to a quarter, a drive
## at +1 doubles it, and anything the mean can produce beyond that saturates
## rather than runs away.
static func reward_gain_for_dan(dan: float) -> float:
	return clampf(1.0 + dan, 0.25, 2.0)


func _on_startled(intensity: float, reason: String) -> void:
	learn(float(REWARDS["startle"]) * clampf(intensity, 0.0, 1.0))
	startled.emit(intensity, reason)


## Everything anyone outside is allowed to read: FlyBrain's key set, exactly,
## plus `tier`.
func state() -> Dictionary:
	var kcs: Array[int] = ([] as Array[int])
	for kc in _kc_active:
		kcs.append(int(kc))
	var mods: Dictionary = _sketch.circadian_clock.get_circadian_modifiers()
	return {
		"heading_rad": _heading_rad,
		"dominant_trigram": TRIGRAM_NAMES[clampi(dominant_wedge(), 0, 7)],
		"target_alignment": float(_sketch.central_complex.target_alignment()),
		"coherence": _coherence,
		"cx_activity": Array(_activity),
		"target_rad": float(_sketch.central_complex.target_heading),
		"has_target": bool(_sketch.central_complex.has_target),
		"startle": _startle,
		"curl": clampf(_startle, 0.0, 1.0),
		"is_startled": _is_startled,
		"looming": float(_sketch.optic_lobe.looming) if _sketch.optic_lobe != null else 0.0,
		"optic_drift_rad": float(_sketch.optic_lobe.drift_rad()) if _sketch.optic_lobe != null else 0.0,
		"pdf": _pdf,
		"phase": String(mods.get("phase_name", "Day")),
		"solar_hour": float(_sketch.circadian_clock.solar_hour),
		"habit_bias": predict_habit_bias(),
		"kc_active": kcs,
		"kc_count": kcs.size(),
		"peers": peers,
		"tier": tier(),
	}


## The wedge the bump is standing in, the way the sketch's central complex
## names it, so `dominant_trigram` reads the same on both tiers.
func dominant_wedge() -> int:
	var best: int = 0
	for w in range(8):
		if _activity[w] > _activity[best]:
			best = w
	return best


## The eight wedge means, normalised, which is Body.activity on this tier.
func activity() -> PackedFloat32Array:
	return _activity.duplicate()


# ============================== THE BUS =====================================
#
# The router is FlyBrain's, verbatim: N7 keeps ONE router and does not fork it.
# What this tier adds is the two senses the sixteen slots have no room for --
# a touch and a radio presence -- captured on the way past and returned to the
# caller with the composed brain's own answer, so route_sense() means here
# exactly what it means there.

func attach_bus(topic: RefCounted) -> void:
	_sketch.attach_bus(topic)


func detach_bus() -> void:
	_sketch.detach_bus()


func _on_sense(msg: Dictionary) -> void:
	route_sense(msg)


func route_sense(msg: Dictionary) -> String:
	if typeof(msg) == TYPE_DICTIONARY and String(msg.get("kind", "")) == "sense":
		var organ: String = String(msg.get("organ", ""))
		var value: Variant = msg.get("value", null)
		var skill_kind: String = FlyBrainScript.skill_reward_kind(msg)
		if skill_kind != "":
			reward_event(skill_kind)
			return "tarsi"
		match organ:
			"tarsi":
				_touch = clampf(FlyBrainScript._num(value, "valence",
					FlyBrainScript._num(value, "strength", 0.0)), -1.0, 1.0)
			"wificsi":
				_wificsi = clampf(FlyBrainScript._num(value, "presence",
					FlyBrainScript._num(value, "rssi_norm", 0.0)), 0.0, 1.0)
	return String(_sketch.route_sense(msg))


func bus_tick(dt_sec: float) -> void:
	var pending: PackedFloat32Array = _sketch._pending
	var senses: Array = []
	for f in pending:
		senses.append(float(f))
	var sample: Dictionary = {
		"eye": _sketch._eye_frame,
		"accel": _sketch._accel,
		"gyro_yaw_rate": _sketch._yaw_rate,
		"senses": senses,
	}
	fuse_bearing(dt_sec)
	if not is_nan(bearing_rad):
		sample["heading_deg"] = rad_to_deg(bearing_rad)
	sample["solar_hour"] = bus_hour()
	sample["line_drives"] = line_input.duplicate()
	advance(sample, int(round(dt_sec * 1_000_000.0)))
	_sketch._eye_frame = null
	_sketch.routed = 0


## B1 -- `elapsed_us` OF REAL TIME, LIVED BY THE CELLS IN THEIR OWN STEPS.
## EACH SAMPLE KEEPS ITS OWN INTERVAL. The sample is held over the interval it
## was handed with -- never over time that passed before it: time left owed
## (a step remainder, or steps the compute budget left for the next tick) is
## lived later with ITS OWN sample, oldest first. A cell step is fed the
## sample of the interval it starts in, so an input is never dated before its
## interval; a step that runs over into the next interval is at most one cell
## step late for it. The eye's frame is one frame: seen by the first step of
## its own interval, or, when its whole interval was shorter than a step and
## fell inside another's, by the next step (never an earlier one).
## Owed time past MAX_CATCHUP_MS is STALE: dropped oldest first with the samples
## it was owed for (an interval cut by the drop loses its eye frame with the
## dropped part: _drop_stale), counted as skipped and said in a log line that
## says what went with it. A negative `elapsed_us` (a clock that went
## back) steps nothing, counts nothing as passed and is said aloud.
## Returns the steps run. With no network loaded nothing steps and nothing is
## counted.
func advance(sample: Dictionary, elapsed_us: int) -> int:
	if native == null and net == null:
		return 0
	if elapsed_us < 0:
		_went_back(-elapsed_us)
		return 0
	if elapsed_us == 0:
		return 0
	_passed_us += elapsed_us
	_owed.append({"sample": sample, "us": elapsed_us, "stepped": 0})
	_owed_us += elapsed_us
	var cap_us: int = MAX_CATCHUP_MS * 1000
	if _owed_us > cap_us:
		var stale_us: int = _owed_us - cap_us
		var gone: String = _drop_stale(stale_us)
		_skip(stale_us, (("a gap of %d ms in one tick (the app was not running)" % (elapsed_us / 1000)) if elapsed_us > cap_us
			else (("the time the app was not running, replayed faster than the cells step: %d ms owed; the oldest %d ms, stale"
				% [(stale_us + cap_us) / 1000, stale_us / 1000]) if catching_up
			else ("the script brain cannot keep up: %d ms owed; the oldest %d ms, stale"
				% [(stale_us + cap_us) / 1000, stale_us / 1000]))) + ", dropped with " + gone)
	var step_s: float = float(_cell_step_us) / 1_000_000.0
	var t0: int = Clock.now_us()
	var ran: int = 0
	while _owed_us >= _cell_step_us:
		feed(_step_sample(), step_s)
		_consume_owed(_cell_step_us)
		_lived_us += _cell_step_us
		_cell_steps += 1
		ran += 1
		if Clock.now_us() - t0 > STEP_BUDGET_US:
			break
	return ran


## (bg1) THE CATCH-UP ON RETURN (hexy_view's replay of the kept rows). The rows
## of the time away arrive many to a frame, far faster than the cells step, so
## owed time piles to the cap during the replay: that is the time away, not a
## brain that cannot keep up in the present. On: a drop at the cap is said as
## the time away. Off (the replay ended): what is still owed is the time away
## that was not lived, settled as skipped at once, so the first ticks on
## screen start owing nothing (they used to inherit ~3 s owed and say "cannot
## keep up" on every tick after a return).
var catching_up: bool = false


func catch_up(on: bool) -> void:
	catching_up = on
	if on or _owed_us <= 0:
		return
	var us: int = _owed_us
	var gone: String = _drop_stale(us)
	_skip(us, "the time the app was not running, not lived by the end of the replay, dropped with " + gone)


## The sample of the owed interval the next step starts in (the oldest). Its
## eye frame is seen once: by this interval's first step, or carried from an
## interval a step swallowed whole -- unless this interval brings a newer one.
func _step_sample() -> Dictionary:
	var head: Dictionary = _owed[0]
	var s: Dictionary = head["sample"]
	head["stepped"] = int(head["stepped"]) + 1
	if s.get("eye", null) != null:
		# This interval's first step (the frame is stripped after it); a newer
		# frame supersedes one carried from a swallowed interval.
		head["sample"] = _without_eye(s)
		_carried_eye = null
		return s
	if _carried_eye != null:
		var with_eye: Dictionary = s.duplicate()
		with_eye["eye"] = _carried_eye
		_carried_eye = null
		return with_eye
	return s


static func _without_eye(s: Dictionary) -> Dictionary:
	var out: Dictionary = s.duplicate()
	out["eye"] = null
	return out


## One step's time, taken from the oldest owed intervals. An interval a step
## swallowed whole (no step started in it) hands its eye frame to the next step.
func _consume_owed(us: int) -> void:
	_owed_us -= us
	while us > 0 and not _owed.is_empty():
		var head: Dictionary = _owed[0]
		var take: int = mini(us, int(head["us"]))
		head["us"] = int(head["us"]) - take
		us -= take
		if int(head["us"]) <= 0:
			if int(head["stepped"]) == 0 and (head["sample"] as Dictionary).get("eye", null) != null:
				_carried_eye = (head["sample"] as Dictionary)["eye"]
			_owed.pop_front()


## Stale owed time, dropped oldest first, WITH THE SAMPLES IT WAS OWED FOR. An
## interval dropped whole takes its sample whole. An interval CUT (its oldest
## part stale, the rest still owed) gives up the dropped part's share of its
## sample: its eye frame -- one frame, seen by the interval's first step, which
## lay in the dropped part -- goes with it, and only its levels (the motion,
## the sixteen senses, the heading and the hour, held evenly over the interval)
## are held over the part still owed, inside the interval's own time. A frame
## carried from a swallowed interval for the next step goes too. So a dropped
## event is never delivered late. Returns what went, for the log line.
func _drop_stale(us: int) -> String:
	_owed_us -= us
	var whole: int = 0
	var frames: int = 0
	var cut_kept_us: int = -1
	while us > 0 and not _owed.is_empty():
		var head: Dictionary = _owed[0]
		var take: int = mini(us, int(head["us"]))
		head["us"] = int(head["us"]) - take
		us -= take
		var s: Dictionary = head["sample"]
		var has_frame: bool = s.get("eye", null) != null
		if int(head["us"]) <= 0:
			whole += 1
			if has_frame:
				frames += 1
			_owed.pop_front()
		else:
			cut_kept_us = int(head["us"])
			if has_frame:
				frames += 1
				head["sample"] = _without_eye(s)
	if _carried_eye != null:
		frames += 1
	_carried_eye = null
	var said: String = "%d interval%s whole" % [whole, "" if whole == 1 else "s"]
	if cut_kept_us >= 0:
		said += " and one cut to its last %d ms (its levels held over that part only)" % (cut_kept_us / 1000)
	if frames > 0:
		said += "; %d eye frame%s dropped with %s, never seen late" % [frames, "" if frames == 1 else "s",
			"it" if frames == 1 else "them"]
	return "their samples: " + said


## A clock that went back: nothing stepped, nothing counted, said aloud.
func _went_back(us: int) -> void:
	_went_back_us += us
	_back_events += 1
	print("hexy ffbrain: the clock went back %d ms -- nothing stepped, nothing counted as passed (%d times, %d ms in all)"
			% [us / 1000, _back_events, _went_back_us / 1000])


## Time the cells did not live through, counted and said aloud: the first
## time, whenever its kind changes (a pause, or falling behind), then every
## 60th of a kind that repeats each tick.
func _skip(us: int, why_skip: String) -> void:
	_skipped_us += us
	_skip_events += 1
	var kind: String = "pause" if why_skip.contains("not running") else "behind"
	var changed: bool = kind != _skip_kind
	_skip_kind = kind
	_skip_why = why_skip
	if _skip_events == 1 or changed or _skip_events % 60 == 0:
		print("hexy ffbrain: %d ms not stepped -- %s (skipped %d ms in all)" % [us / 1000, why_skip, _skipped_us / 1000])


## B3 -- the hour this beat spends. One clock for both tiers: the composed
## FlyBrain holds the told hour, the offset and the wall seam.
func bus_hour() -> float:
	return float(_sketch.bus_hour())


## The local wall-clock hour, [0, 24), read through the composed FlyBrain.
func wall_hour() -> float:
	return float(_sketch.wall_hour())


func optic_drift_rate() -> float:
	if _sketch.optic_lobe == null:
		return 0.0
	var unit: float = clampf(_sketch.optic_lobe.drift_rad() / (PI * 0.5), -1.0, 1.0)
	return unit * OPTIC_DRIFT_MAX_RAD_PER_SEC


func phase_fields() -> Dictionary:
	return _sketch.phase_fields()


# -- FlyBrain's static helpers, mirrored so the surfaces match exactly --------

static func _num(value: Variant, key: String, fallback: float) -> float:
	return FlyBrainScript._num(value, key, fallback)


static func skill_reward_kind(msg: Dictionary) -> String:
	return FlyBrainScript.skill_reward_kind(msg)


static func _floats(value: Variant, count: int) -> Array:
	return FlyBrainScript._floats(value, count)


static func _text_vec3(text: String) -> Array:
	return FlyBrainScript._text_vec3(text)


static func _vec3(value: Variant, fallback: Vector3) -> Vector3:
	return FlyBrainScript._vec3(value, fallback)


static func _to_f32(src: Variant) -> PackedFloat32Array:
	if typeof(src) == TYPE_PACKED_FLOAT32_ARRAY:
		return src as PackedFloat32Array
	var out: PackedFloat32Array = PackedFloat32Array()
	if typeof(src) in [TYPE_ARRAY, TYPE_PACKED_FLOAT64_ARRAY]:
		out.resize(src.size())
		for i in range(src.size()):
			out[i] = float(src[i])
	return out

## The manifest's exact cell group, or absent when it is missing.
func cells(group: String) -> Variant:
	var ids: PackedInt32Array = _role(group)
	return _mean_of(ids) if not ids.is_empty() else null

func clear_compass() -> void:
	_sketch._heading_deg = NAN
	bearing_rad = NAN


## THE BEARING THE APP READS AND SENDS, as the original's FlyBrain.feed step 2
## fuses it: the gyroscope's yaw (plus the eye's optomotor drift) turns it at
## once, the latched compass pulls it with BEARING_PULL_S (dt-correct
## 1 - e^(-dt/2 s)). bus_tick hands this bearing, not the raw compass, to the
## ring's compass current; feed() keeps the bearing it is handed. NAN until a
## compass has read, and again after clear_compass(): no compass, no bearing.
func fuse_bearing(dt_sec: float) -> void:
	if is_nan(_sketch._heading_deg):
		bearing_rad = NAN
		return
	var world: float = fposmod(deg_to_rad(_sketch._heading_deg), TAU)
	if is_nan(bearing_rad):
		bearing_rad = world
		return
	var dt: float = maxf(dt_sec, 0.0)
	var turned: float = bearing_rad + (_sketch._yaw_rate + optic_drift_rate()) * dt
	var diff: float = fposmod(world - turned + PI, TAU) - PI
	bearing_rad = fposmod(turned + diff * (1.0 - exp(-dt / BEARING_PULL_S)), TAU)
