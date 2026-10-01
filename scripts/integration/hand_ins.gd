extends RefCounted
## THE HAND-INS. A tech never reaches across the layer table for what another
## tech owns; the shell, which may load all six, hands it in here. One call,
## idempotent, made when the ring is built.
##
##   receiver (tech)                    provider (tech)          frozen source did
##   OracleSense.manifest_reader (q6)   FlySkillMemory (brain)   preload brain/fly_skill_memory.gd
##   HexyStore.character_script (journal) Character (brain)      preload brain/character.gd
##
## Hand-ins whose provider is not ported yet stay unset, and each receiver
## documents what it does then:
##   Q6Core.attach_native(plugin)          senses/voice: the IxMnn singleton
##   Pacing.use_config(cfg)                HexyConfig
##   FlyConnectome.external_models_dir     voice: ModelStore.get_external_storage_dir()
##   FlySkillMemory.encoder_factory        voice: MnnRuntime.new
##   Character.msg_schema                  bus schema HexyMsg (scripts/core/msg.gd)
##   HexyStore.msg_schema                  bus schema HexyMsg (scripts/core/msg.gd)

const OracleSenseScript = preload("res://scripts/logic/q6/oracle_sense.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")


static func wire() -> void:
	OracleSenseScript.manifest_reader = FlySkillMemoryScript
	HexyStoreScript.character_script = CharacterScript
