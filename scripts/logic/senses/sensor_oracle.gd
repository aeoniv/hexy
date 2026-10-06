class_name SensorOracle
extends Node
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")

## Autonomous 8x8 Cybernetic Sensor Fusion Engine (Machine Context x Human Activity)
##
## THE 8x8 PARADIGM:
## Lower Trigram (Inner / Substrate) = 8 Machine Environmental States
## Upper Trigram (Outer / Action)    = 8 Human Activity & Habit Disciplines
## Combined: 8 x 8 = 64 King Wen Hexagrams

## >>> NOT ABSENT-AWARE (s2 learning port note; logic unchanged, frozen behaviour).
## >>> The readings start at INVENTED values -- current_lux 250, proximity 5.0,
## >>> battery 100, solar_hour 12, gravity (0, -9.8, 0) -- and
## >>> build_sense_vector() emits them as if measured whenever no seam ever
## >>> overwrote them (desktop, headless, or a phone without that sensor).
## >>> Nothing in the port constructs a SensorOracle yet. It MUST be made
## >>> absent-aware (an unmeasured reading is absent, never a default) before
## >>> the ring or any shell code uses it. Ledger: tests/parity/parity.json notes.

## HAND-INS (senses may load only itself; the frozen file preloaded
## scripts/seam.gd and called HexyMsg), set by scripts/integration/hand_ins.gd
## and read at call time:
##   seam        Seam (voice): the handshaken IxMnn for lux/proximity/battery.
##               None: those three keep their last values -- what the desktop
##               already did, where Seam.ixmnn() answers null.
##   msg_schema  HexyMsg (mesh): shapes the substrate-punishment sense. None:
##               the punishment is not published (the edge is still tracked).
static var seam: Script = null
static var msg_schema: Object = null

signal shake_started()
signal shake_progress(progress: float)
signal shake_cast_completed(wen: int, moving_line: int, bits: int)
signal autonomous_mutation_stepped(new_bits: int, moving_line: int, reason: String)
signal autonomous_thought_requested(prompt: String)
signal sensor_telemetry_updated(grav: Vector3, heading: float, jerk: float, lower: int, upper: int)

@export var enabled: bool = false
@export var shake_threshold: float = 18.0
@export var energy_to_cast: float = 85.0
@export var settle_duration: float = 0.55

# Trigram definitions (0..7)
const TRIGRAM_NAMES: Array[String] = [
	"坤 Earth", "震 Thunder", "坎 Water", "兌 Lake",
	"艮 Mountain", "離 Fire", "巽 Wind", "乾 Heaven"
]

# 8 Machine Environmental Substrates (Lower Trigram)
const MACHINE_NAMES: Array[String] = [
	"Sanctuary (Location Stillness)",
	"Thermal/Power Surge",
	"Battery Energy Reserve",
	"Acoustic Atmosphere",
	"Surface / Desk Rest",
	"Solar Photosphere (Light)",
	"Geomagnetic Flux",
	"Circadian Solar Noon"
]

# 8 Human Habit & Activity Disciplines (Upper Trigram)
const HUMAN_NAMES: Array[String] = [
	"Sleep Hygiene (Night Rest)",
	"Locomotion (Steps & Cadence)",
	"Hydration & Metabolic Pacing",
	"Tactile Grip & Intentional Holding",
	"Deep Work (Screen-Down Focus)",
	"Active Gaze & Screen Engagement",
	"Breath & Handling Equanimity",
	"Upright Spine & Posture"
]

# Sovereign Homeostatic Anchor
var current_hex_bits: int = 0b111111 # (upper_human << 3) | lower_machine
var anchor_hex_bits: int = 0b111111
var anchor_grav: Vector3 = Vector3(0.0, -9.8, 0.0)
var anchor_heading: float = 0.0
var anchor_lux: float = 250.0

# Filtered Afferent Sensor Telemetry
var filtered_grav: Vector3 = Vector3(0.0, -9.8, 0.0)
var filtered_gyro: Vector3 = Vector3.ZERO
var filtered_mag: Vector3 = Vector3.ZERO
var filtered_jerk: float = 0.0
var current_heading_deg: float = 0.0
var current_lux: float = 250.0
var current_proximity: float = 5.0 # cm (>= 5.0 clear, < 2.5 covered)
var current_battery: float = 100.0 # %
var solar_hour: float = 12.0

# Dynamic Kinetic Excitation & Line Strain Field
var kinetic_excitation: float = 0.0
var line_strains: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var last_mutation_time: float = 0.0
const MUTATION_COOLDOWN: float = 3.5

# Alchemical Huohoutu Fire Pacing (火候)
var civil_fire_dwell: float = 0.0
const CIVIL_FIRE_THRESHOLD: float = 2.5 # 1 complete resting breath
var last_target_bits: int = -1
var step_mutation_count: int = 0

# Coin Toss Divination State
var shake_energy: float = 0.0
var last_shake_time: float = 0.0
var is_shaking: bool = false
var last_haptic_time: float = 0.0

var current_machine_tri: int = 7 # Heaven
var current_human_tri: int = 7   # Heaven

## THE ORACLE OWNS NO BRAIN. It used to build its own central complex and its
## own giant fiber, step those, and leave the character's copies cold -- so the
## glass read one brain while a different one did the living. Now the oracle
## only builds the sample and hands it to the single brain the character owns.
var store: Node = null

## Latest 16-input sense vector, kept so a reader can see what was projected.
var last_sense_vector: PackedFloat32Array = PackedFloat32Array()

## Live extras, when the phone has them. Neutral 0.5 when it does not.
var current_thermal: float = -1.0
var current_peer_count: int = 0
var current_breath_rate: float = -1.0


## The oracle is handed the store; it reaches for nothing on its own.
func bind(s: Node) -> void:
	store = s


func _ready() -> void:
	last_sense_vector.resize(16)
	last_sense_vector.fill(0.0)
	anchor_grav = Vector3(0.0, -9.8, 0.0)
	filtered_grav = anchor_grav
	var time_dict = Clock.the().local_time()
	solar_hour = float(time_dict.get("hour", 12)) + float(time_dict.get("minute", 0)) / 60.0
	_classify_both_trigrams()


## Detects Samsung Galaxy Z Fold 4 Tabletop Flex Mode:
## - Hinge angled (gravity split between Y and Z axes: |y| in 4.5..9.0 and |z| in 3.5..8.5)
## - Phone is stationary on a desk (filtered_jerk < 0.25 and filtered_gyro.length() < 0.2)
func is_flex_mode_tabletop() -> bool:
	var y_component := absf(filtered_grav.y)
	var z_component := absf(filtered_grav.z)
	var is_angled := (y_component >= 4.5 and y_component <= 9.0) and (z_component >= 3.5 and z_component <= 8.5)
	var is_resting_flat := filtered_jerk < 0.25 and filtered_gyro.length() < 0.2
	return is_angled and is_resting_flat


func set_enabled(val: bool) -> void:
	enabled = val
	if not enabled:
		shake_energy = 0.0
		is_shaking = false
		kinetic_excitation = 0.0
		for i in range(6):
			line_strains[i] = 0.0


func inject_manual_state(bits: int, _moving_line: int = -1) -> void:
	current_hex_bits = bits
	anchor_hex_bits = bits
	anchor_grav = filtered_grav
	anchor_heading = current_heading_deg
	anchor_lux = current_lux
	current_machine_tri = bits & 0x07
	current_human_tri = (bits >> 3) & 0x07
	kinetic_excitation = 0.0
	for i in range(6):
		line_strains[i] = 0.0
	last_mutation_time = Clock.now_ms() * 0.001 + 2.5


func _process(delta: float) -> void:
	var now: float = Clock.now_ms() * 0.001
	
	# 1. Raw sensor acquisition & smoothing
	# (B13 slice 2) the one seam; a frame with a reading absent is skipped.
	var acc_v: Variant = MotionSeam.accelerometer()
	var grav_v: Variant = MotionSeam.gravity()
	var gyro_v: Variant = MotionSeam.gyroscope()
	var mag_v: Variant = MotionSeam.magnetometer()
	if not (acc_v is Vector3 and grav_v is Vector3 and gyro_v is Vector3 and mag_v is Vector3):
		return
	var raw_acc: Vector3 = acc_v
	var raw_grav: Vector3 = grav_v
	var raw_gyro: Vector3 = gyro_v
	var raw_mag: Vector3 = mag_v
	
	if raw_grav.length_squared() > 1.0:
		filtered_grav = filtered_grav.lerp(raw_grav, delta * 8.0)
	elif raw_acc.length_squared() > 1.0:
		filtered_grav = filtered_grav.lerp(raw_acc, delta * 2.0)
		
	filtered_gyro = filtered_gyro.lerp(raw_gyro, delta * 12.0)
	if raw_mag.length_squared() > 1.0:
		filtered_mag = filtered_mag.lerp(raw_mag, delta * 5.0)
		
	var linear_vec: Vector3 = raw_acc - filtered_grav
	var jerk: float = linear_vec.length()
	filtered_jerk = lerp(filtered_jerk, jerk, delta * 10.0)
	
	if filtered_mag.length_squared() > 0.01:
		var heading_rad: float = atan2(-filtered_mag.x, -filtered_mag.y)
		current_heading_deg = posmod(rad_to_deg(heading_rad), 360.0)
		
	_sample_hardware_extensions()
	
	var time_dict = Clock.the().local_time()
	solar_hour = float(time_dict.get("hour", 12)) + float(time_dict.get("minute", 0)) / 60.0

	## W10a -- THE ORACLE IS NO LONGER A HALTERES PRODUCER. It used to publish
	## its own `accel`/`gyro_yaw_rate` Sense every frame while `HexySenses`
	## published another from the same two engine calls, so the giant fiber
	## saw the same motion twice from two clocks. `HexySenses.poll()` is the
	## one producer now; the oracle keeps only what nothing else measures --
	## its substrate punishments.
	_check_substrate_punishments()

	# 2. Coin toss divination
	if jerk > shake_threshold:
		shake_energy = min(shake_energy + jerk * delta * 12.0, 100.0)
		last_shake_time = now
		if not is_shaking:
			is_shaking = true
			shake_started.emit()
		if now - last_haptic_time > 0.11:
			Input.vibrate_handheld(18)
			last_haptic_time = now
		shake_progress.emit(clamp(shake_energy / energy_to_cast, 0.0, 1.0))
		return
	elif is_shaking:
		if now - last_shake_time > settle_duration:
			if shake_energy >= energy_to_cast:
				_execute_coin_toss_cast()
			is_shaking = false
			shake_energy = 0.0
		return
	else:
		shake_energy = max(0.0, shake_energy - delta * 25.0)

	# 3. Classify Machine and Human Trigrams
	_classify_both_trigrams()

	# 4. Sensor mode line strain & autonomous mutation
	if not enabled:
		sensor_telemetry_updated.emit(filtered_grav, current_heading_deg, filtered_jerk, current_machine_tri, current_human_tri)
		return

	_update_habit_line_strains(delta)
	sensor_telemetry_updated.emit(filtered_grav, current_heading_deg, filtered_jerk, current_machine_tri, current_human_tri)

	var target_bits: int = (current_human_tri << 3) | current_machine_tri
	
	# --- ALCHEMICAL FIRE PACING (HUOHOUTU 火候圖) ---
	# Branch 1: Civil Fire (文火 Stillness Dwell - 1 Resting Breath)
	if target_bits != current_hex_bits:
		if target_bits == last_target_bits:
			var stillness: float = clamp(1.0 - (filtered_jerk / 1.6 + filtered_gyro.length() / 1.2), 0.0, 1.0)
			var is_tabletop: bool = is_flex_mode_tabletop()
			if stillness > 0.4 or is_tabletop:
				var rate_multiplier: float = 2.0 if is_tabletop else 1.15
				civil_fire_dwell += delta * maxf(stillness, 0.5) * rate_multiplier
				if civil_fire_dwell >= CIVIL_FIRE_THRESHOLD and (now - last_mutation_time >= 2.0):
					var diff: int = current_hex_bits ^ target_bits
					var bit_to_flip: int = 0
					for b in range(6):
						if ((diff >> b) & 1) == 1:
							bit_to_flip = b
							break
					
					current_hex_bits ^= (1 << bit_to_flip)
					anchor_hex_bits = current_hex_bits
					anchor_grav = filtered_grav
					anchor_heading = current_heading_deg
					anchor_lux = current_lux
					civil_fire_dwell = 0.0
					last_mutation_time = now
					step_mutation_count += 1
					
					var is_yang: bool = ((current_hex_bits >> bit_to_flip) & 1) == 1
					var line_names: Array[String] = ["Body", "Food", "Breath", "Rest", "Focus", "Connection"]
					var reason: String = "Civil Fire (文火): 1 Breath Stillness Anchor ➔ Line %d (%s) %s" % [
						bit_to_flip + 1,
						line_names[bit_to_flip],
						"Ignited into Yang ⚊" if is_yang else "Yielded into Yin ⚋"
					]
					Input.vibrate_handheld(25)
					autonomous_mutation_stepped.emit(current_hex_bits, bit_to_flip, reason)
			else:
				civil_fire_dwell = max(0.0, civil_fire_dwell - delta * 0.5)
		else:
			last_target_bits = target_bits
			civil_fire_dwell = 0.0
	else:
		civil_fire_dwell = 0.0

	# Branch 2: Martial Fire (武火 Kinetic Excitation Shaking)
	if kinetic_excitation >= 0.85 and (now - last_mutation_time >= MUTATION_COOLDOWN):
		if target_bits != current_hex_bits:
			var diff: int = current_hex_bits ^ target_bits
			var bit_to_flip: int = 0
			for b in range(6):
				if ((diff >> b) & 1) == 1:
					bit_to_flip = b
					break
			
			current_hex_bits ^= (1 << bit_to_flip)
			anchor_hex_bits = current_hex_bits
			anchor_grav = filtered_grav
			anchor_heading = current_heading_deg
			anchor_lux = current_lux
			kinetic_excitation = 0.0
			civil_fire_dwell = 0.0
			last_mutation_time = now
			step_mutation_count += 1
			
			var is_yang: bool = ((current_hex_bits >> bit_to_flip) & 1) == 1
			var line_names: Array[String] = ["Body", "Food", "Breath", "Rest", "Focus", "Connection"]
			var reason: String = "Martial Fire (武火): Kinetic Surge ➔ Line %d (%s) %s" % [
				bit_to_flip + 1,
				line_names[bit_to_flip],
				"Ignited into Yang ⚊" if is_yang else "Yielded into Yin ⚋"
			]
			Input.vibrate_handheld(25)
			autonomous_mutation_stepped.emit(current_hex_bits, bit_to_flip, reason)


func _classify_both_trigrams() -> void:
	current_machine_tri = _classify_machine_trigram()
	current_human_tri = _classify_human_trigram()


func _classify_machine_trigram() -> int:
	# Machine Substrate Classification:
	# 4 Mountain: Desk / Surface rest
	var is_desk_flat: bool = (abs(filtered_grav.z) > 8.0 or abs(filtered_grav.y) > 9.0) and filtered_jerk < 0.12 and filtered_gyro.length() < 0.08
	if is_desk_flat and current_proximity >= 3.0:
		return 4 # Mountain (Desk Rest)
		
	# 5 Fire: Open Sunlight / Bright Photosphere
	if current_lux > 3500.0:
		return 5 # Fire (Photosphere)
		
	# 2 Water: Battery Reserve Depleted
	if current_battery < 25.0:
		return 2 # Water (Energy Depth)
		
	# 0 Earth: Night / Dark Dormancy
	if (solar_hour >= 23.0 or solar_hour < 5.5) and current_lux < 20.0:
		return 0 # Earth (Sanctuary)
		
	# 7 Heaven: Solar Noon Apex
	if solar_hour >= 11.0 and solar_hour <= 14.5 and current_lux > 400.0:
		return 7 # Heaven (Solar Peak)
		
	# 6 Wind: Strong Geomagnetic Alignment
	if current_heading_deg < 30.0 or current_heading_deg > 330.0 or (current_heading_deg > 150.0 and current_heading_deg < 210.0):
		return 6 # Wind (Planetary Flux)
		
	# 3 Lake: Open Ambient Atmosphere
	if current_lux > 150.0:
		return 3 # Lake (Atmosphere)
		
	# 1 Thunder: Electrical / Power Excitation
	return 1 # Thunder (Surge)


func _classify_human_trigram() -> int:
	# Human Habit & Activity Classification:
	# 4 Mountain: Deep Work Screen-Down Eclipse
	var is_screen_down: bool = (filtered_grav.z < -7.0 and current_proximity < 2.5)
	if is_screen_down:
		return 4 # Mountain (Deep Work Focus)
		
	# 1 Thunder: Locomotion / Cadence / Steps
	var is_moving: bool = (filtered_jerk > 2.5 or kinetic_excitation > 0.45)
	if is_moving:
		return 1 # Thunder (Locomotion Steps)
		
	# 7 Heaven: Upright Spine & Alert Vertical Posture
	var is_upright: bool = (filtered_grav.y < -7.5 and abs(filtered_grav.z) < 4.8)
	if is_upright:
		return 7 # Heaven (Upright Posture)
		
	# 0 Earth: Sleep Stillness
	if (solar_hour >= 22.5 or solar_hour < 6.0) and filtered_jerk < 0.15:
		return 0 # Earth (Sleep Rest)
		
	# 6 Wind: Breath & Handling Equanimity (Smooth, low gyro jitter)
	var is_calm_held: bool = (filtered_gyro.length() < 0.22 and not is_screen_down)
	if is_calm_held and is_upright:
		return 6 # Wind (Breath Equanimity)
		
	# 5 Fire: Active Visual Screen Focus
	if current_proximity >= 4.0 and abs(filtered_grav.z) > 3.0:
		return 5 # Fire (Active Screen Gaze)
		
	# 3 Lake: Intentional Tactile Holding
	if filtered_gyro.length() > 0.1:
		return 3 # Lake (Tactile Contact)
		
	# 2 Water: Metabolic Nutrition / Rest Window
	return 2 # Water (Metabolic Pacing)


func _update_habit_line_strains(delta: float) -> void:
	# Strain accumulation towards habit disciplines:
	# L1: Body (Movement)
	line_strains[0] = lerp(line_strains[0], clamp(filtered_jerk / 6.0, 0.0, 1.0), delta * 3.0)
	# L2: Food / Battery
	line_strains[1] = lerp(line_strains[1], clamp((100.0 - current_battery) / 80.0, 0.0, 1.0), delta * 2.0)
	# L3: Breath (Gyro smoothness)
	line_strains[2] = lerp(line_strains[2], clamp(filtered_gyro.length() / 2.0, 0.0, 1.0), delta * 4.0)
	# L4: Rest (Night darkness)
	var night_factor: float = 1.0 if (solar_hour >= 23.0 or solar_hour < 6.0) else 0.0
	line_strains[3] = lerp(line_strains[3], night_factor, delta * 3.0)
	# L5: Focus (Screen-down)
	var focus_factor: float = 1.0 if (filtered_grav.z < -7.0 and current_proximity < 2.5) else 0.0
	line_strains[4] = lerp(line_strains[4], focus_factor, delta * 4.0)
	# L6: Connection (Heading alignment)
	var heading_flux: float = abs(sin(deg_to_rad(current_heading_deg)))
	line_strains[5] = lerp(line_strains[5], heading_flux, delta * 2.0)
	
	var total_flux: float = float(line_strains[0] + line_strains[2] + line_strains[4]) * 0.4
	if total_flux > 0.25:
		kinetic_excitation = min(1.0, kinetic_excitation + total_flux * delta * 0.45)
	else:
		kinetic_excitation = max(0.0, kinetic_excitation - delta * 0.40)


func _sample_hardware_extensions() -> void:
	# THE HANDSHAKE IS THE GATE. Each of these three was fenced by a
	# `has_method`, which a JNISingleton answers false for, so lux, proximity
	# and battery never moved off their defaults on any device. Past
	# `Seam.ixmnn()` the aar is ixmnn/4 and owns all three.
	var mnn: Object = seam.ixmnn() if seam != null else null
	if mnn != null:
		var lux_val := float(mnn.call("get_ambient_lux"))
		if lux_val >= 0.0:
			current_lux = lerp(current_lux, lux_val, 0.15)
		var prox := float(mnn.call("get_proximity"))
		if prox >= 0.0:
			current_proximity = prox
		var bat := float(mnn.call("get_battery_level"))
		if bat >= 0.0:
			current_battery = bat


func _execute_coin_toss_cast() -> void:
	var bits: int = 0
	var moving_lines: Array[int] = []
	for line in range(6):
		var coin1: int = 3 if randf() > 0.5 else 2
		var coin2: int = 3 if randf() > 0.5 else 2
		var coin3: int = 3 if randf() > 0.5 else 2
		var sum: int = coin1 + coin2 + coin3
		var is_yang: bool = (sum == 7 or sum == 9)
		if is_yang:
			bits |= (1 << line)
		if sum == 6 or sum == 9:
			moving_lines.append(line)
			
	var primary_moving: int = -1
	if moving_lines.size() > 0:
		primary_moving = moving_lines[randi() % moving_lines.size()]
		
	inject_manual_state(bits, primary_moving)
	_reward("cast_confirmed")
	step_mutation_count = 0
	Input.vibrate_handheld(45)
	shake_cast_completed.emit(-1, primary_moving, bits)


## The 16 cybernetic senses, as one flat vector for the mushroom body:
## 8 machine substrate readings, then 8 human activity readings.
func build_sense_vector() -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(16)
	v[0] = clampf(current_lux / 1000.0, 0.0, 1.0)
	v[1] = clampf(current_battery / 100.0, 0.0, 1.0)
	v[2] = clampf(solar_hour / 24.0, 0.0, 1.0)
	v[3] = clampf(kinetic_excitation, 0.0, 1.0)
	v[4] = clampf(absf(filtered_grav.x) / 9.8, 0.0, 1.0)
	v[5] = clampf(absf(filtered_grav.y) / 9.8, 0.0, 1.0)
	v[6] = clampf(absf(filtered_grav.z) / 9.8, 0.0, 1.0)
	v[7] = clampf(filtered_jerk / 5.0, 0.0, 1.0)
	v[8] = clampf(float(current_machine_tri) / 7.0, 0.0, 1.0)
	v[9] = clampf(float(current_human_tri) / 7.0, 0.0, 1.0)
	v[10] = clampf(current_heading_deg / 360.0, 0.0, 1.0)
	v[11] = 1.0 if is_flex_mode_tabletop() else 0.0
	v[12] = clampf(current_proximity / 5.0, 0.0, 1.0)
	# The three that used to be a constant 0.5 apiece.
	v[13] = clampf(current_thermal / 60.0, 0.0, 1.0) if current_thermal >= 0.0 else 0.5
	v[14] = clampf(float(current_peer_count) / 8.0, 0.0, 1.0)
	v[15] = clampf(current_breath_rate / 30.0, 0.0, 1.0) if current_breath_rate >= 0.0 else 0.5
	last_sense_vector = v
	return v


## Builds the sample dictionary the fly brain reads.
func build_brain_sample(raw_acc: Vector3) -> Dictionary:
	return {
		"accel": raw_acc,
		"gyro_yaw_rate": filtered_gyro.z + (float(store.get("swarm_yaw")) if store != null and store.get("swarm_yaw") != null else 0.0),
		"solar_hour": solar_hour,
		"heading_deg": current_heading_deg,
		"senses": build_sense_vector(),
		"peers": current_peer_count,
	}


## THE SUBSTRATE PUNISHES. Two things the phone does to itself are real
## dopaminergic events, and both are edges rather than levels: the brain learns
## once per crossing, not once per frame for as long as it is hot or empty.
const THERMAL_THROTTLE_C := 45.0
const BATTERY_CRITICAL := 0.10

var _thermal_throttling: bool = false
var _battery_critical: bool = false


## W8d/W10a: THE ONE SENSE DOOR THIS FILE PUBLISHES THROUGH, and the only
## one. Set by whoever wires the bus (`HexyTopic`). There is no fallback: a
## null topic means the punishment is dropped with a `push_error`, because a
## second, direct writer into the homeostat is the thing the bus removed.
##
## `_reward("cast_confirmed")` therefore no longer reaches the brain at all --
## it names no line in REWARD_LINE, and a reward with no line is not a tarsi
## touch. A cast is a glass event; if it should move a line, it needs a line.
var topic: RefCounted = null


## THE SUBSTRATE'S TWO PUNISHMENTS, AS A TARSAL TOUCH. Neither is a line a
## sensor holds all the time; each is one signed drain on the line it hurts
## most, the same shape [Character.route_sense] already reads any tarsi
## touch as -- so this file need not know a KC or a reward exists, only that
## a touch may drain a line.
const REWARD_LINE := {
	"thermal_throttle": 0,  # Character.LINE_BODY -- the substrate itself is hot.
	"battery_critical": 1,  # Character.LINE_FOOD -- starving for power.
}
const REWARD_AMOUNT := -0.5  # Character.TARSI_MAX_STRENGTH, the floor of it.


## Fires a named reward, AND THE BUS IS THE ONLY WAY OUT. W10a removed the
## `topic == null` fallback that called `ch.reward_event()` directly: a second
## writer into the homeostat is exactly what the bus exists to abolish, and a
## silent fallback meant the wiring could rot without any test noticing. An
## unbound topic is now a wiring bug and says so.
func _reward(kind: String) -> void:
	var line: int = int(REWARD_LINE.get(kind, -1))
	if line < 0:
		return
	if topic == null:
		push_error("SensorOracle: no topic bound; the substrate punishment '%s' has nowhere to go" % kind)
		return
	if msg_schema == null:
		return
	var t_ns: int = Clock.now_ns()
	topic.publish("/sense", msg_schema.sense("tarsi", kind, t_ns,
		{"line": line, "amount": REWARD_AMOUNT}, {}))


## Edge-detects the two substrate punishments off the last sampled hardware.
func _check_substrate_punishments() -> void:
	var hot: bool = current_thermal >= THERMAL_THROTTLE_C
	if hot and not _thermal_throttling:
		_reward("thermal_throttle")
	_thermal_throttling = hot

	var starving: bool = (current_battery / 100.0) < BATTERY_CRITICAL
	if starving and not _battery_critical:
		_reward("battery_critical")
	_battery_critical = starving


func get_moon_phase() -> Dictionary:
	var now_unix: int = Clock.wall_now_s()
	var synodic_month: float = 29.53058867 * 86400.0
	var diff: float = float(now_unix - 1704974220)
	var ratio: float = fposmod(diff, synodic_month) / synodic_month
	var p_name: String = ""
	var p_emoji: String = ""
	if ratio < 0.06 or ratio >= 0.94:
		p_name = "New Moon"
		p_emoji = "🌑"
	elif ratio < 0.22:
		p_name = "Waxing Crescent"
		p_emoji = "🌒"
	elif ratio < 0.28:
		p_name = "First Quarter"
		p_emoji = "🌓"
	elif ratio < 0.44:
		p_name = "Waxing Gibbous"
		p_emoji = "🌔"
	elif ratio < 0.56:
		p_name = "Full Moon"
		p_emoji = "🌕"
	elif ratio < 0.72:
		p_name = "Waning Gibbous"
		p_emoji = "🌖"
	elif ratio < 0.78:
		p_name = "Last Quarter"
		p_emoji = "🌗"
	else:
		p_name = "Waning Crescent"
		p_emoji = "🌘"
	return {"ratio": ratio, "name": p_name, "emoji": p_emoji}


func get_sun_cycle() -> Dictionary:
	var period: String = ""
	if solar_hour >= 11.0 and solar_hour <= 14.0:
		period = "Solar Noon ☀️"
	elif solar_hour > 14.0 and solar_hour <= 18.0:
		period = "Afternoon Light 🌤️"
	elif solar_hour > 18.0 and solar_hour <= 20.5:
		period = "Dusk / Sunset 🌅"
	elif solar_hour > 20.5 or solar_hour < 5.5:
		period = "Night Sanctuary 🌌"
	elif solar_hour >= 5.5 and solar_hour < 8.0:
		period = "Dawn / Sunrise 🌄"
	else:
		period = "Morning Radiance ☀️"
	return {"hour": solar_hour, "period": period}


const HUMAN_INFO: Array[Dictionary] = [
	{"trigram": 0, "name": "Sleep Hygiene", "zh": "坤 Earth", "icon": "🌙", "cue": "Melatonin Sanctuary & Nocturnal Stillness", "action": "Body resting horizontally in quiet darkness. Melatonin surge & cellular recovery active."},
	{"trigram": 1, "name": "Locomotion Cadence", "zh": "震 Thunder", "icon": "⚡", "cue": "Walking Steps & Bipedal Agitation", "action": "Kinetic vitality & walking steps detected. Dynamic movement awakening spinal energy."},
	{"trigram": 2, "name": "Metabolic Pacing", "zh": "坎 Water", "icon": "💧", "cue": "Hydration & Nutritional Window", "action": "Fluid balance and digestive pacing. Sustaining physiological depth without spikes."},
	{"trigram": 3, "name": "Tactile Grip", "zh": "兌 Lake", "icon": "🤲", "cue": "Mindful Touch & Device Holding", "action": "Conscious tactile contact with vessel. Micro-kinetic gestures reflecting present awareness."},
	{"trigram": 4, "name": "Deep Work Focus", "zh": "艮 Mountain", "icon": "🏔️", "cue": "Screen-Down Occlusion & Cognitive Stillness", "action": "Phone turned face-down. Digital distractions muted, sensory inputs drawn inward."},
	{"trigram": 5, "name": "Active Screen Gaze", "zh": "離 Fire", "icon": "👁️", "cue": "Lucid Visual Engagement", "action": "Visual awareness focused on the luminous screen. Intentional cognition and lucid consultation."},
	{"trigram": 6, "name": "Breath Equanimity", "zh": "巽 Wind", "icon": "🌬️", "cue": "Smooth Respiration & Gentle Handling", "action": "Low gyroscope jitter and steady posture. Parasympathetic nervous system coherence active."},
	{"trigram": 7, "name": "Upright Spine", "zh": "乾 Heaven", "icon": "🏛️", "cue": "Alert Vertical Posture & Dignity", "action": "Spine aligned vertically against gravitational axis. Chest open, dignified alertness established."}
]

const MACHINE_INFO: Array[Dictionary] = [
	{"trigram": 0, "name": "Night Sanctuary", "zh": "坤 Earth", "icon": "🌌", "hardware": "Circadian Darkness & Location Stillness", "status": "Ambient photons minimal (<20 lux). Physical location stationary and sheltered."},
	{"trigram": 1, "name": "Power Surge", "zh": "震 Thunder", "icon": "⚡", "hardware": "Electrical Current & Thermal Surge", "status": "Charging current flowing into lithium cell or thermal excitation elevated."},
	{"trigram": 2, "name": "Battery Energy Depth", "zh": "坎 Water", "icon": "🔋", "hardware": "Chemical Energy Depletion", "status": "Battery reserves below 25%. Electrochemical potential entering deep conservation."},
	{"trigram": 3, "name": "Ambient Atmosphere", "zh": "兌 Lake", "icon": "🌤️", "hardware": "Barometric & Photon Environment", "status": "Balanced daylight/indoor lux (>150 lux). Pleasant atmospheric equilibrium."},
	{"trigram": 4, "name": "Surface / Desk Rest", "zh": "艮 Mountain", "icon": "🧱", "hardware": "Horizontal Planar Ground Contact", "status": "Phone resting flat on table/desk (Gz = -9.8 m/s²). Substrate completely immobilized."},
	{"trigram": 5, "name": "Solar Photosphere", "zh": "離 Fire", "icon": "☀️", "hardware": "Direct High-Illuminance Sunlight", "status": "Lux sensor reading > 3500 lux. Immersed in full solar spectrum photosphere."},
	{"trigram": 6, "name": "Geomagnetic Flux", "zh": "巽 Wind", "icon": "🧭", "hardware": "Magnetic Meridian Azimuth Corridor", "status": "Magnetometer aligned with Earth's North-South magnetic corridor."},
	{"trigram": 7, "name": "Solar Noon Apex", "zh": "乾 Heaven", "icon": "☀️", "hardware": "Circadian Solar Zenith", "status": "Local solar hour between 11:00 and 14:30. Diurnal solar cycle at maximum elevation."}
]

func get_human_info(trigram_idx: int) -> Dictionary:
	return HUMAN_INFO[clamp(trigram_idx, 0, 7)]

func get_machine_info(trigram_idx: int) -> Dictionary:
	return MACHINE_INFO[clamp(trigram_idx, 0, 7)]

func get_telemetry_snapshot() -> Dictionary:
	return {
		"gravity": filtered_grav,
		"gyro": filtered_gyro,
		"heading": current_heading_deg,
		"jerk": filtered_jerk,
		"lux": current_lux,
		"proximity": current_proximity,
		"battery": current_battery,
		"solar_hour": solar_hour,
		"kinetic_excitation": kinetic_excitation,
		"line_strains": line_strains.duplicate(),
		"shake_energy": shake_energy,
		"shake_progress": clamp(shake_energy / energy_to_cast, 0.0, 1.0),
		"dwell_progress": kinetic_excitation,
		"lower_trigram": current_machine_tri,
		"upper_trigram": current_human_tri,
		"machine_trigram": current_machine_tri,
		"human_trigram": current_human_tri,
		"machine_name": MACHINE_NAMES[current_machine_tri],
		"human_name": HUMAN_NAMES[current_human_tri],
		"candidate_trigram": current_machine_tri,
		"current_bits": current_hex_bits,
		"candidate_bits": current_hex_bits,
		"is_shaking": is_shaking,
		"civil_fire_dwell": civil_fire_dwell,
		"civil_fire_ratio": clamp(civil_fire_dwell / CIVIL_FIRE_THRESHOLD, 0.0, 1.0),
		"moon": get_moon_phase(),
		"sun": get_sun_cycle()
	}
