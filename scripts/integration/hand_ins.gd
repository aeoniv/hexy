extends RefCounted
## THE HAND-INS. A tech never reaches across the layer table for what another
## tech owns; the shell, which may load all six, hands it in here. One call,
## idempotent, made when the ring is built.
##
##   receiver (tech)                       provider (tech)                frozen source did
##   OracleSense.manifest_reader (q6)      FlySkillMemory (brain)         preload brain/fly_skill_memory.gd
##   HexyStore.character_script (journal)  Character (brain)              preload brain/character.gd
##   Q6Core.attach_native(plugin) (q6)     Seam.ixmnn() (voice)           q6.gd called Seam.ixmnn()
##   FlySkillMemory.encoder_factory (brain) MnnRuntime.new (voice)        preload brain/mnn_runtime.gd
##   FlyConnectome.external_models_dir (brain) ModelStore.get_external_storage_dir() (voice)
##                                                                        called ModelStore directly
##
## What each voice hand-in is with no plugin (desktop, headless, every test):
##   Q6Core gets null -> the desktop arithmetic, exactly as when the seam
##     answered null; FlySkillMemory gets an MnnRuntime whose ffbrain_encode is
##     the ref path, the same floats as no hand-in; FlyConnectome gets
##     "user://models", the dir it already tried. On a phone: the handshaken
##     IxMnn, the native encode, /storage/emulated/0/Android/data/<pkg>/files.
## FlyConnectome.REQUIRED_PLUGIN_VERSION is a literal in brain; it is held
## equal to MnnRuntime.REQUIRES by tests/voice/test_voice_hand_ins.gd and
## tests/voice/test_connectome_plugin_compatibility_voice.gd.
##
## ORDERING. Q6Core reads its native source in _init and FlyConnectome reads
## the models dir when it loads, so wire() must run before the first cube or
## connectome is built; nothing the ring builds before wire() holds either.
##
## Hand-ins whose provider is not ported yet stay unset, and each receiver
## documents what it does then:
##   Pacing.use_config(cfg)                HexyConfig
##   Qwen.config (voice)                   HexyConfig (null: MAX_TOKENS, answers not clipped)
##   Character.msg_schema                  bus schema HexyMsg (scripts/core/msg.gd)
##   HexyStore.msg_schema                  bus schema HexyMsg (scripts/core/msg.gd)

const OracleSenseScript = preload("res://scripts/logic/q6/oracle_sense.gd")
const Q6CoreScript = preload("res://scripts/logic/q6/q6_core.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")
const SeamScript = preload("res://scripts/logic/voice/seam.gd")
const MnnRuntimeScript = preload("res://scripts/logic/voice/mnn_runtime.gd")
const ModelStoreScript = preload("res://scripts/logic/voice/model_store.gd")


static func wire() -> void:
	OracleSenseScript.manifest_reader = FlySkillMemoryScript
	HexyStoreScript.character_script = CharacterScript
	Q6CoreScript.attach_native(SeamScript.ixmnn())
	FlySkillMemoryScript.encoder_factory = Callable(MnnRuntimeScript, "new")
	FlyConnectomeScript.external_models_dir = ModelStoreScript.get_external_storage_dir()
