extends RefCounted
## THE HAND-INS. A tech never reaches across the layer table for what another
## tech owns; the shell, which may load all six, hands it in here. One call,
## idempotent, made when the ring is built -- BEFORE any tech is constructed
## (scripts/integration/ring.gd wires first, then builds; tests/test_shell_wiring.gd
## pins it).
##
## OFFLINE: NO SURPRISE NETWORK. The shell may start the mesh (Wmn.start,
## MeshFabric.start, MeshPeer.start, LanMesh.start -- each opens a socket and
## broadcasts) ONLY from an explicit user action, never from wire(), the Ring,
## a tick or a boot path. Nothing here starts it. tests/mesh/test_no_surprise_network.gd
## pins it.
##
## WIRED HERE (static hand-ins, set by wire()):
##   receiver (tech)                      provider (tech)          frozen source did
##   OracleSense.manifest_reader (q6)     FlySkillMemory (brain)   preload brain/fly_skill_memory.gd
##   Senses.debounce_script (senses)      Lattice (q6)             class Debounce (core/iching/debounce.gd)
##   HexyGauge.king_wen (senses)          KingWen (q6)             preload core/iching/king_wen.gd
##   HexyStore.character_script (journal) Character (brain)        preload brain/character.gd
##   Consents.store (senses)              SafeWrite (journal)      preload core/safe_write.gd
##   Character.msg_schema (brain)         HexyMsg (mesh)           called HexyMsg (core/msg.gd)
##   HexyStore.msg_schema (journal)       HexyMsg (mesh)           called HexyMsg (core/msg.gd)
##   WatcherOutput.msg_schema (senses)    HexyMsg (mesh)           called HexyMsg (core/msg.gd)
##   HexyAddon.msg_schema (senses)        HexyMsg (mesh)           called HexyMsg (core/msg.gd) in add-ons
##   Room.cast_script (mesh)              Cast (q6)                called Cast.room_cast
##   Room.graph_script (mesh)             Q6 (q6)                  called Q6.distance
##   Wmn.cast_script (mesh)               Cast (q6)                called Cast.throws_of
##   Wmn.relation_script (mesh)           PairRelation (q6)        preload core/relation/relation.gd
##
## UNWIRED: the provider is not ported yet. Each receiver documents what it
## does with nothing handed in:
##   receiver (tech)                      provider                                    with none
##   Q6Core.attach_native(plugin) (q6)    senses/voice: the IxMnn singleton          the desktop arithmetic
##   Pacing.use_config(cfg) (q6)          HexyConfig                                  the consts
##   FlyConnectome.external_models_dir    voice: ModelStore.get_external_storage_dir() user://models only (desktop answer)
##   FlySkillMemory.encoder_factory       voice: MnnRuntime.new                       the ref path (desktop answer)
##   Senses.config (senses)               HexyConfig.peek()                           period_ms 3500
##   DeviceProfile.model_store (senses)   voice: ModelStore                           chat_lane "", RAM engine-only
##   MeshPeer.adapter_script (mesh)       senses: MeshAdapter (adapters/mesh_adapter.gd) LAN backend only
##   Wmn.config_peek (mesh)               HexyConfig.peek()                           q6 mass on the wire, topk 8 (config defaults)
##   DuetCue.name_rule (mesh)             brain: TeachingSupport (learning/teaching_support.gd) no learned cue minted or accepted
##
## PER INSTANCE (bound by whoever builds the instance; the ring binds none
## of these yet -- its Senses has no store and no bus):
##   Senses.bind(store) / bind_bus(topic)        journal HexyStore / mesh HexyTopic
##   IxBodyAdapter.bind_deps(broker, consent)    mesh Broker / Consents.resolve
##   IxLocAdapter.bind_deps(consent, place_sink) Consents.resolve / the place sink
##   SoundSkillSession.bind(capture) (journal)   the mic capture node
## (FlyConnectome.override_pack_dir is a developer/CLI pack override, not a hand-in.)

const OracleSenseScript = preload("res://scripts/logic/q6/oracle_sense.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const LatticeScript = preload("res://scripts/logic/q6/lattice.gd")
const GaugeScript = preload("res://scripts/logic/senses/gauge.gd")
const KingWenScript = preload("res://scripts/logic/q6/king_wen.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")
const ConsentsScript = preload("res://scripts/logic/senses/consents.gd")
const SafeWriteScript = preload("res://scripts/logic/journal/safe_write.gd")
const HexyMsgScript = preload("res://scripts/logic/mesh/msg.gd")
const WatcherOutputScript = preload("res://scripts/logic/senses/watcher/output.gd")
const HexyAddonScript = preload("res://scripts/logic/senses/addon.gd")
const CastScript = preload("res://scripts/logic/q6/cast.gd")
const Q6GraphScript = preload("res://scripts/logic/q6/graph.gd")
const PairRelationScript = preload("res://scripts/logic/q6/relation.gd")
const RoomScript = preload("res://scripts/logic/mesh/room.gd")
const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")


static func wire() -> void:
	OracleSenseScript.manifest_reader = FlySkillMemoryScript
	SensesScript.debounce_script = LatticeScript
	GaugeScript.king_wen = KingWenScript
	HexyStoreScript.character_script = CharacterScript
	ConsentsScript.store = SafeWriteScript
	CharacterScript.msg_schema = HexyMsgScript
	HexyStoreScript.msg_schema = HexyMsgScript
	WatcherOutputScript.msg_schema = HexyMsgScript
	HexyAddonScript.msg_schema = HexyMsgScript
	RoomScript.cast_script = CastScript
	RoomScript.graph_script = Q6GraphScript
	WmnScript.cast_script = CastScript
	WmnScript.relation_script = PairRelationScript
