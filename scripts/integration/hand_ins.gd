extends RefCounted
## THE HAND-INS. A tech never reaches across the layer table for what another
## tech owns; the shell, which may load all six, hands it in here. One call,
## idempotent, made when the ring is built -- BEFORE any tech is constructed
## (scripts/integration/ring.gd wires first, then builds; tests/test_shell_wiring.gd
## pins it).
##
## WIRED HERE (static hand-ins, set by wire()). Each row: the receiver and its
## tech in parentheses, then the provider and its tech in parentheses (the
## layer test reads these two and draws the hand-in edges): a tech, (floor),
## (clock) for the one clock, (shell) for the shell's own drawer, (native) for
## a plugin pointer the shell handshakes and injects, (value) for a plain
## value the shell computes (a path, no code).
##   receiver (tech)                      provider (tech)          frozen source did
##   Senses.debounce_script (senses)      Lattice (q6)             class Debounce (core/iching/debounce.gd)
##   HexyGauge.king_wen (senses)          KingWen (q6)             preload core/iching/king_wen.gd
##   HexyStore.character_script (journal) Character (brain)        preload brain/character.gd
##   Consents.store (senses)              SafeWrite (journal)      preload core/safe_write.gd
##   OracleTendency.day_source (q6)       Clock.local_day_now (clock) (B1) read the UTC unix day itself
##   Character.msg_schema (brain)        HexyMsg (floor)          called HexyMsg (core/msg.gd)
##   HexyStore.msg_schema (journal)       HexyMsg (floor)          called HexyMsg (core/msg.gd)
##   WatcherOutput.msg_schema (senses)    HexyMsg (floor)          called HexyMsg (core/msg.gd)
##   HexyAddon.msg_schema (senses)        HexyMsg (floor)          called HexyMsg (core/msg.gd) in add-ons
##   Room.cast_script (mesh)              Cast (q6)                called Cast.room_cast
##   Room.graph_script (mesh)             Q6 (q6)                  called Q6.distance
##   Wmn.cast_script (mesh)               Cast (q6)                called Cast.throws_of
##   Wmn.relation_script (mesh)           PairRelation (q6)        preload core/relation/relation.gd
##   MatchWish.rule_script (mesh)         BirthMatch (q6)          (B18) called BirthMatch.compare
##   Q6Core.attach_native(plugin) (q6)    IxMnn (native)           q6.gd called Seam.ixmnn()
##   FlySkillMemory.attach_native(plugin) (brain) IxMnn (native)    preload brain/mnn_runtime.gd
##   FlyConnectome.external_models_dir (brain) the models folder (value)
##                                                                 called ModelStore.get_external_storage_dir()
##   DeviceProfile.model_store (senses)   ModelStore (voice)       preload brain/model_store.gd
##   LightAdapter.skill_window (senses)   SkillWindow (brain)      preload core/learning/skill_window.gd
##   SensorRig.skill_window (senses)      SkillWindow (brain)      preload core/learning/skill_window.gd
##   SensorRig.oracle_rig (senses)        OracleRig (q6)           preload core/iching/oracle_rig.gd
##   SensorRig.oracle_feed_script (senses) OracleFeed (q6)         preload core/iching/oracle_feed.gd
##   SensorRig.safe_write (senses)        SafeWrite (journal)      preload core/safe_write.gd
##   SkillLesson.msg_schema (brain)       HexyMsg (floor)          preload core/msg.gd (+ named HexyTopic)
##   DuetCue.name_rule (mesh)             TeachingSupport (brain)  called TeachingSupport.validate_skill_name
##   SensorOracle.seam (senses)           Seam (voice)             preload scripts/seam.gd
##   SensorOracle.msg_schema (senses)     HexyMsg (floor)          called HexyMsg.sense
##   WatcherSessionAnchor.seam (senses)   Seam (voice)             preload scripts/seam.gd
##   MicBandFeed.seam (senses)            Seam (voice)             preload scripts/seam.gd
##   Pacing.use_config(cfg) (q6)          HexyConfig (shell)       HexyConfig.peek()
##   Qwen.config (voice)                  HexyConfig (shell)       HexyConfig.peek()
##   Senses.config (senses)               HexyConfig (shell)       HexyConfig.peek()
##   Wmn.config_peek (mesh)               HexyConfig.peek (shell)  HexyConfig.peek()
##   MeshPeer.plugin (mesh)               IxMesh (native)          (B6) mesh_peer.gd looked the singleton up behind an adapter
##   IxVoiceAdapter.native (senses)       IxVoice (native)         (pv1) the adapter looked the singleton up itself
##   SongStore.native (journal)          IxCap (native)           (sp1) chosen audio documents
##   IxBodyAdapter.native (senses)        IxBody (native)          (pv1) the adapter looked the singleton up itself
##   MotionSeam.sample_source (senses)    IxMnn.keep_sensors (native) (B13s2) new: off screen the engine reads nothing
##   MotionSeam.off_screen (senses)       the activity's pause (shell) (B13s2) new: set by screen() below
##   IxKeepAdapter.drain_source (senses)  IxMnn.keep_drain (native) (cu1) new: the beat rows kept off screen
##   IxKeepAdapter.inbox_source (senses)  IxMesh.keep_inbox_drain (native) (cu1) new: the payloads kept off screen
##
## (B6, rule R10) THE HAND-IN LAYER FIX. Two hand-ins pointed against the load
## table: HexyMsg (mesh) was handed into journal while mesh loads journal, and
## Seam (voice) into Q6Core while voice loads q6. The schema now lives in the
## floor (scripts/logic/floor/msg.gd), which every tech may load, and Q6Core
## and MeshPeer are handed plugin POINTERS: the shell runs each plugin's
## version handshake (Seam.ixmnn(), ixmesh() below) and injects the object, so
## no tech's code is handed across. tests/test_layers.gd draws these rows as
## edges and finds the load graph with them acyclic, with no exception.
## (B6c) The last two loops closed the same two ways: FlySkillMemory is handed
## the IxMnn pointer as Q6Core is (and calls ffbrain_encode on it itself), and
## the two pure maps of a channel manifest moved into q6 (OracleSense), which
## brain loads, so q6 is handed nothing.
##
## PER INSTANCE (bound by whoever builds the instance; the ring binds none
## of these yet -- its Senses has no store and no bus; (s7) the six lines are
## fed by the ring's actions through Senses.feed_addons, see
## scripts/integration/actions.gd). (W-b) The script add-ons are loaded by
## scripts/integration/addon_host.gd (HexyAddons.load_all) on a bus of their
## own -- a HexyTopic and a Broker, the two keys an add-on reads -- that
## neither the brain nor the store is on, so no add-on Sense reaches a line;
## the test fixture addons/hexy_example is never put on it:
##   Senses.bind(store) / bind_bus(topic)        journal HexyStore / mesh HexyTopic
##   IxBodyAdapter.bind_deps(broker, consent)    mesh Broker / Consents.resolve
##   IxLocAdapter.bind_deps(consent, place_sink) (B3) bound by the ring's actions
##                                               (actions.gd): Consents.resolve
##                                               ("place"); its `fixed` signal is
##                                               the shell's place, no sink
##   MicBandFeed.session                         (B3, D34) the mic's holder now,
##                                               "sound_skill" | "shared_act" | "";
##                                               not bound: (W-b) a sound skill
##                                               holds the microphone through
##                                               actions.gd hold_mic, from its
##                                               start to its stop
## (B3) THE ONE REQUESTER: none of the above asks the OS for a permission;
## only the shell's allow_all does (scripts/integration/actions.gd).
##   SoundSkillSession.bind(capture) (journal)   the mic capture node
##   MatchWish.new(key, rule, own_figure)        (B18) own_figure = Callable(tick_time, "birth_figure"); rule = Callable(), the static rule_script answers
##   Mnn.use_stand_in(node) (voice)              TESTS ONLY; the product never binds it
## (FlyConnectome.override_pack_dir is a developer/CLI pack override, not a hand-in.)
## (MicBandFeed has no class_name: the row names the script
## scripts/logic/senses/learning/mic_band_feed.gd.)
##
## What each voice hand-in is with no plugin (desktop, headless, every test):
##   Q6Core gets null -> the desktop arithmetic, exactly as when the seam
##     answered null; FlySkillMemory gets null too -> its encode is the ref
##     path, the same floats as before; FlyConnectome gets
##     "user://models", the dir it already tried; DeviceProfile gets the RAM
##     thresholds and detect_total_ram_bytes it had frozen. On a phone: the
##     handshaken IxMnn, the native encode, /storage/emulated/0/Android/data/<pkg>/files.
## FlyConnectome.REQUIRED_PLUGIN_VERSION is a literal in brain; it is held
## equal to MnnRuntime.REQUIRES by tests/voice/test_voice_hand_ins.gd and
## tests/voice/test_connectome_plugin_compatibility_voice.gd.
##
## >>> OFFLINE RULE: the shell may call ModelFetch.ensure(tier) (or any fetch)
## >>> ONLY from an explicit user action: (W-b) the act download {pack: "voice"
## >>> | "finder"}, whose one door is scripts/integration/packs.gd
## >>> download_requested (one ModelFetch, one download at a time; the voice
## >>> size by the memory gate); never at boot, on a timer, on a tick, or from
## >>> wire(). tests/voice/test_offline.gd scans scripts/ for it.
##
## >>> THE MESH RULE (B6, D35, D37; replaces the old "only a tap starts the
## >>> mesh"): the mesh starts with the app, with no tap -- it waits for
## >>> Android's Nearby devices grant and starts by itself when it comes. Its one
## >>> link is the ixmesh plugin (Nearby: Bluetooth and the Wi-Fi radio directly
## >>> between phones); nothing goes to the internet and nothing through a
## >>> router. The app opens no socket of its own; the one internet use in the
## >>> whole app is the models' download, the voice pack and the finder's
## >>> model, each by the act download (scripts/logic/voice/model_fetch.gd,
## >>> D40). tests/mesh/test_no_surprise_network.gd pins it.

const OracleTendencyScript = preload("res://scripts/logic/q6/oracle_tendency.gd")
const Q6CoreScript = preload("res://scripts/logic/q6/q6_core.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const LatticeScript = preload("res://scripts/logic/q6/lattice.gd")
const GaugeScript = preload("res://scripts/logic/senses/gauge.gd")
const KingWenScript = preload("res://scripts/logic/q6/king_wen.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")
const ConsentsScript = preload("res://scripts/logic/senses/consents.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const HexyMsgScript = preload("res://scripts/logic/floor/msg.gd")
const WatcherOutputScript = preload("res://scripts/logic/senses/watcher/output.gd")
const HexyAddonScript = preload("res://scripts/logic/senses/addon.gd")
const CastScript = preload("res://scripts/logic/q6/cast.gd")
const Q6GraphScript = preload("res://scripts/logic/q6/graph.gd")
const PairRelationScript = preload("res://scripts/logic/q6/relation.gd")
const RoomScript = preload("res://scripts/logic/mesh/room.gd")
const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")
const MatchWishScript = preload("res://scripts/logic/mesh/match_wish.gd")
const BirthMatchScript = preload("res://scripts/logic/q6/match.gd")
const DeviceProfileScript = preload("res://scripts/logic/senses/device_profile.gd")
const SeamScript = preload("res://scripts/logic/voice/seam.gd")
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")
const LightAdapterScript = preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const SkillWindowScript = preload("res://scripts/logic/brain/learning/skill_window.gd")
const SensorRigScript = preload("res://scripts/logic/senses/learning/sensor_rig.gd")
const OracleRigScript = preload("res://scripts/logic/q6/oracle_rig.gd")
const OracleFeedScript = preload("res://scripts/logic/q6/oracle_feed.gd")
const SkillLessonScript = preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const DuetCueScript = preload("res://scripts/logic/mesh/duet_cue.gd")
const TeachingSupportScript = preload("res://scripts/logic/brain/learning/teaching_support.gd")
const SensorOracleScript = preload("res://scripts/logic/senses/sensor_oracle.gd")
const SessionAnchorScript = preload("res://scripts/logic/senses/watcher/session_anchor.gd")
const MicBandFeedScript = preload("res://scripts/logic/senses/learning/mic_band_feed.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const PacingScript = preload("res://scripts/logic/q6/pacing.gd")
const QwenScript = preload("res://scripts/logic/voice/qwen.gd")
const MeshPeerScript = preload("res://scripts/logic/mesh/mesh_peer.gd")
const IxVoiceAdapterScript = preload("res://scripts/logic/senses/adapters/ixvoice_adapter.gd")
const IxBodyAdapterScript = preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")
const MotionSeamScript = preload("res://scripts/logic/senses/motion_seam.gd")
const KeepAdapterScript = preload("res://scripts/logic/senses/adapters/ixkeep_adapter.gd")


static func wire() -> void:
	SensesScript.debounce_script = LatticeScript
	GaugeScript.king_wen = KingWenScript
	HexyStoreScript.character_script = CharacterScript
	ConsentsScript.store = SafeWriteScript
	OracleTendencyScript.day_source = Callable(Clock, "local_day_now")
	CharacterScript.msg_schema = HexyMsgScript
	HexyStoreScript.msg_schema = HexyMsgScript
	WatcherOutputScript.msg_schema = HexyMsgScript
	HexyAddonScript.msg_schema = HexyMsgScript
	RoomScript.cast_script = CastScript
	RoomScript.graph_script = Q6GraphScript
	WmnScript.cast_script = CastScript
	WmnScript.relation_script = PairRelationScript
	MatchWishScript.rule_script = BirthMatchScript
	Q6CoreScript.attach_native(SeamScript.ixmnn())
	FlySkillMemoryScript.attach_native(SeamScript.ixmnn())
	FlyConnectomeScript.external_models_dir = ModelStoreScript.get_external_storage_dir()
	DeviceProfileScript.model_store = ModelStoreScript
	LightAdapterScript.skill_window = SkillWindowScript
	SensorRigScript.skill_window = SkillWindowScript
	SensorRigScript.oracle_rig = OracleRigScript
	SensorRigScript.oracle_feed_script = OracleFeedScript
	SensorRigScript.safe_write = SafeWriteScript
	SkillLessonScript.msg_schema = HexyMsgScript
	DuetCueScript.name_rule = TeachingSupportScript
	SensorOracleScript.seam = SeamScript
	SensorOracleScript.msg_schema = HexyMsgScript
	SessionAnchorScript.seam = SeamScript
	MicBandFeedScript.seam = SeamScript
	MeshPeerScript.plugin = ixmesh()
	IxVoiceAdapterScript.native = ixvoice()
	IxBodyAdapterScript.native = ixbody()
	MotionSeamScript.sample_source = keep_sensors()
	KeepAdapterScript.drain_source = door_of(SeamScript.ixmnn(), "keep_drain")
	KeepAdapterScript.inbox_source = door_of(ixmesh(), "keep_inbox_drain")
	# (pv3) Native camera pointer only; the take test covers this block.
	wire_camera()
	wire_config(ConfigScript.peek())
	# (ch1) The phone's language, for Qwen's answer and the hexagram speech.
	QwenScript.language = OS.get_locale_language()


## (B6) THE MESH PLUGIN, HANDSHAKEN: the IxMesh singleton when the plugin is in
## this build and answers the version MeshPeer was written against, else null
## (desktop, headless, every test: the mesh is then absent and says so). The
## handshake is the voice seam's one check (Seam.check), run here by the shell.
static func ixmesh() -> Object:
	if not Engine.has_singleton("IxMesh"):
		return null
	var node: Object = Engine.get_singleton("IxMesh")
	return node if SeamScript.check(node, MeshPeerScript.REQUIRES, "mesh") else null


## (pv1) THE VOICE PLUGIN, HANDSHAKEN: the IxVoice singleton when the plugin is
## in this build and answers the version IxVoiceAdapter was written against
## (ixvoice/2), else null (desktop, headless, every test: the adapter then
## reads plugin_unavailable). Handing in the pointer opens nothing: the ear,
## the mouth, the pulse and the chirp start only when a caller arms the adapter.
static func ixvoice() -> Object:
	if not Engine.has_singleton("IxVoice"):
		return null
	var node: Object = Engine.get_singleton("IxVoice")
	return node if SeamScript.check(node, IxVoiceAdapterScript.REQUIRES, "voice") else null


## (B13 slice 2) THE KEEP SERVICE'S SENSOR DOOR: IxMnn.keep_sensors on the
## handshaken IxMnn, else an empty Callable (desktop, headless, every test: off
## screen every motion and compass reading is then absent).
static func keep_sensors() -> Callable:
	return keep_sensors_of(SeamScript.ixmnn())


## A lambda, not Callable(node, "keep_sensors"): a Callable on the plugin
## singleton reads is_valid() false (the JNISingleton answers its Java methods
## through call, not has_method), so the seam saw no source on the phone and
## every sample read absent (the A22 run, 2026-10-05).
static func keep_sensors_of(node: Object) -> Callable:
	if node == null:
		return Callable()
	return func() -> Variant: return node.call("keep_sensors")


## (cu1) A plugin door as a lambda (as keep_sensors_of, for the same reason),
## or an empty Callable with no plugin (desktop, headless, every test).
static func door_of(node: Object, method: String) -> Callable:
	if node == null:
		return Callable()
	return func() -> Variant: return node.call(method)


## (B13 slice 2) THE SCREEN, handed to the motion seam: the shell calls this at
## the activity's pause (true) and resume (false), and nothing else sets it.
static func screen(off: bool) -> void:
	MotionSeamScript.off_screen = off


## (pv1) THE BODY PLUGIN, HANDSHAKEN the same way: the IxBody singleton when it
## answers ixbody/4 (IxBodyAdapter.REQUIRES), else null. Handing in the pointer
## opens no camera: the front window, the look and the finder start only when a
## caller asks the adapter.
static func ixbody() -> Object:
	if not Engine.has_singleton("IxBody"):
		return null
	var node: Object = Engine.get_singleton("IxBody")
	return node if SeamScript.check(node, IxBodyAdapterScript.REQUIRES, "body") else null


## THE CONFIG DRAWER (HexyConfig, scripts/integration/config.gd). Handed to its
## four readers; the drawer calls this itself when it is built (cfg = itself)
## and when it is forgotten (cfg = null), so the readers always see what
## HexyConfig.peek() would answer -- the frozen readers' own call. wire()
## hands in the drawer that exists; it never builds one (nothing here reads
## or writes user://hexy.cfg). With none: each reader's documented defaults,
## equal to the drawer's schema defaults.
static func wire_config(cfg: Object) -> void:
	PacingScript.use_config(cfg)
	QwenScript.config = cfg
	SensesScript.config = cfg
	WmnScript.config_peek = Callable(ConfigScript, "peek")


## (pv3) IxCapAdapter.native (senses) receives IxCap (native).
## Kept in its own block; no capture caller is wired in this slice.
const IxCapAdapterScript = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")

const SongStoreScript = preload("res://scripts/logic/journal/song_store.gd")

static func wire_camera() -> void:
	var cap: Object = ixcap()
	IxCapAdapterScript.native = cap
	SongStoreScript.native = cap

static func ixcap() -> Object:
	if not Engine.has_singleton("IxCap"):
		return null
	var node: Object = Engine.get_singleton("IxCap")
	return node if SeamScript.check(node, IxCapAdapterScript.REQUIRES, "cap") else null
