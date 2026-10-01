extends RefCounted
## THE HAND-INS. A tech never reaches across the layer table for what another
## tech owns; the shell, which may load all six, hands it in here. One call,
## idempotent, made when the ring is built -- BEFORE any tech is constructed
## (scripts/integration/ring.gd wires first, then builds; tests/test_shell_wiring.gd
## pins it).
##
## WIRED HERE (static hand-ins, set by wire()):
##   receiver (tech)                      provider (tech)          frozen source did
##   OracleSense.manifest_reader (q6)     FlySkillMemory (brain)   preload brain/fly_skill_memory.gd
##   Senses.debounce_script (senses)      Lattice (q6)             class Debounce (core/iching/debounce.gd)
##   HexyGauge.king_wen (senses)          KingWen (q6)             preload core/iching/king_wen.gd
##   HexyStore.character_script (journal) Character (brain)        preload brain/character.gd
##   Consents.store (senses)              SafeWrite (journal)      preload core/safe_write.gd
##   Q6Core.attach_native(plugin) (q6)    Seam.ixmnn() (voice)     q6.gd called Seam.ixmnn()
##   FlySkillMemory.encoder_factory (brain) MnnRuntime.new (voice) preload brain/mnn_runtime.gd
##   FlyConnectome.external_models_dir (brain) ModelStore.get_external_storage_dir() (voice)
##                                                                 called ModelStore directly
##   DeviceProfile.model_store (senses)   ModelStore (voice)       preload brain/model_store.gd
##
## UNWIRED: the provider is not ported yet. Each receiver documents what it
## does with nothing handed in:
##   receiver (tech)                      provider                                    with none
##   Pacing.use_config(cfg) (q6)          HexyConfig                                  the consts
##   Qwen.config (voice)                  HexyConfig                                  frozen defaults: 80 tokens, one sentence
##   Character.msg_schema (brain)         mesh: HexyMsg (scripts/core/msg.gd)         body_msg/phase_msg {} (nothing published)
##   HexyStore.msg_schema (journal)       mesh: HexyMsg                               note_cast puts nothing on a bus
##   WatcherOutput.msg_schema (senses)    mesh: HexyMsg                               live dispatch refused:no_schema
##   Senses.config (senses)               HexyConfig.peek()                           period_ms 3500
##
## PER INSTANCE (bound by whoever builds the instance; the ring binds none
## of these yet -- its Senses has no store and no bus):
##   Senses.bind(store) / bind_bus(topic)        journal HexyStore / mesh HexyTopic
##   IxBodyAdapter.bind_deps(broker, consent)    mesh Broker / Consents.resolve
##   IxLocAdapter.bind_deps(consent, place_sink) Consents.resolve / the place sink
##   SoundSkillSession.bind(capture) (journal)   the mic capture node
##   Mnn.use_stand_in(node) (voice)              TESTS ONLY; the product never binds it
## (FlyConnectome.override_pack_dir is a developer/CLI pack override, not a hand-in.)
##
## What each voice hand-in is with no plugin (desktop, headless, every test):
##   Q6Core gets null -> the desktop arithmetic, exactly as when the seam
##     answered null; FlySkillMemory gets an MnnRuntime whose ffbrain_encode is
##     the ref path, the same floats as no hand-in; FlyConnectome gets
##     "user://models", the dir it already tried; DeviceProfile gets the RAM
##     thresholds and detect_total_ram_bytes it had frozen. On a phone: the
##     handshaken IxMnn, the native encode, /storage/emulated/0/Android/data/<pkg>/files.
## FlyConnectome.REQUIRED_PLUGIN_VERSION is a literal in brain; it is held
## equal to MnnRuntime.REQUIRES by tests/voice/test_voice_hand_ins.gd and
## tests/voice/test_connectome_plugin_compatibility_voice.gd.
##
## >>> OFFLINE RULE: the shell may call ModelFetch.ensure(key) / ensure_all()
## >>> (or any fetch) ONLY from an explicit user action (a tap on "download the
## >>> pack"); never at boot, on a timer, or from wire(). tests/voice/test_offline.gd
## >>> scans scripts/ for it.

const OracleSenseScript = preload("res://scripts/logic/q6/oracle_sense.gd")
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
const DeviceProfileScript = preload("res://scripts/logic/senses/device_profile.gd")
const SeamScript = preload("res://scripts/logic/voice/seam.gd")
const MnnRuntimeScript = preload("res://scripts/logic/voice/mnn_runtime.gd")
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")


static func wire() -> void:
	OracleSenseScript.manifest_reader = FlySkillMemoryScript
	SensesScript.debounce_script = LatticeScript
	GaugeScript.king_wen = KingWenScript
	HexyStoreScript.character_script = CharacterScript
	ConsentsScript.store = SafeWriteScript
	Q6CoreScript.attach_native(SeamScript.ixmnn())
	FlySkillMemoryScript.encoder_factory = Callable(MnnRuntimeScript, "new")
	FlyConnectomeScript.external_models_dir = ModelStoreScript.get_external_storage_dir()
	DeviceProfileScript.model_store = ModelStoreScript
