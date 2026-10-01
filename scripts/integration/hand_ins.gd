extends RefCounted
## THE HAND-INS. A tech never reaches across the layer table for what another
## tech owns; the shell, which may load all six, hands it in here. One call,
## idempotent, made when the ring is built.
##
##   receiver (tech)                    provider (tech)          frozen source did
##   OracleSense.manifest_reader (q6)   FlySkillMemory (brain)   preload brain/fly_skill_memory.gd
##   Senses.debounce_script (senses)    Lattice (q6)             class Debounce (core/iching/debounce.gd)
##   HexyGauge.king_wen (senses)        KingWen (q6)             preload core/iching/king_wen.gd
##
## Hand-ins whose provider is not ported yet stay unset, and each receiver
## documents what it does then:
##   Q6Core.attach_native(plugin)          senses/voice: the IxMnn singleton
##   Pacing.use_config(cfg)                HexyConfig
##   FlyConnectome.external_models_dir     voice: ModelStore.get_external_storage_dir()
##   FlySkillMemory.encoder_factory        voice: MnnRuntime.new
##   Character.msg_schema                  bus schema HexyMsg (scripts/core/msg.gd)
##   Consents.store                        journal: SafeWrite (scripts/core/safe_write.gd)
##   Senses.config                         HexyConfig.peek()
##   Senses.bind(store) / bind_bus(topic)  journal HexyStore / mesh HexyTopic, per instance

const OracleSenseScript = preload("res://scripts/logic/q6/oracle_sense.gd")
const FlySkillMemoryScript = preload("res://scripts/logic/brain/fly_skill_memory.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const LatticeScript = preload("res://scripts/logic/q6/lattice.gd")
const GaugeScript = preload("res://scripts/logic/senses/gauge.gd")
const KingWenScript = preload("res://scripts/logic/q6/king_wen.gd")


static func wire() -> void:
	OracleSenseScript.manifest_reader = FlySkillMemoryScript
	SensesScript.debounce_script = LatticeScript
	GaugeScript.king_wen = KingWenScript
