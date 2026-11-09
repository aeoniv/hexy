class_name LiveDeck
extends Node
## THE SPEAKER END OF THE LIVE WIRE — R5, and it is deliberately almost nothing.
##
## `scripts/net/live_stream.gd` holds the whole protocol: the frame budget, the
## jitter buffer, the schedule, the gap accounting and the drift correction. It
## holds no audio device at all, because a file that reached for one would stop
## being provable headless — the suite runs two of them against each other with a
## fake wire and a dictionary for a clock, and that is only possible because the
## audio leaves as a SIGNAL.
##
## THIS FILE IS THAT SIGNAL'S FAR END, and it is the only place in the feature
## where an `AudioStreamGenerator` exists. Its whole job:
##
##   * hold an `AudioStreamPlayer` whose stream is an `AudioStreamGenerator` at
##     [LiveStreamScript.RATE_HZ], running continuously while a stream is up,
##   * call `LiveStream.drain()` every frame with the SAME monotonic clock the
##     chirp arrivals are stamped in, and only while the generator has room —
##     which is what makes the generator's own buffer, rather than a timer, the
##     thing that paces playback,
##   * turn one frame of signed 16-bit little-endian mono PCM into the float
##     frames `push_frame` wants.
##
## THE PLAYER RUNS EVEN WHEN NOTHING IS ARRIVING. A generator playback that is
## stopped and restarted per stream costs an AudioTrack cold start — the hundreds
## of milliseconds the chirp clock spent itself measuring — right at the moment a
## stream's first frame is due. So it is started when a stream begins and stopped
## when the last one retires, and the gaps in between are the silence the protocol
## already hands over.

const LiveStreamScript = preload("res://scripts/logic/mesh/live_stream.gd")

## Working detail only. The spoken sentences are the protocol's — see the law at
## `LiveStream.said`: one per operation, and this file performs no operations.
signal noted(line: String)

## How much audio the generator holds. Half a second is comfortably more than the
## protocol's own [LiveStream.BUFFER_MS] of scheduling latency, so the generator
## never starves between two `drain` calls; it is not the jitter buffer and it is
## not where lateness is spent.
const GENERATOR_BUFFER_SEC := 0.5

## The stream this deck plays. Set by the wiring; nothing here creates one.
var stream: RefCounted = null
## Monotonic nanoseconds, the same clock `LiveStream` was handed. Injected.
var now_ns: Callable = Callable()

var _player: AudioStreamPlayer = null
var _playback: AudioStreamGeneratorPlayback = null
var _live := 0
var _pushed := 0
var _short_pushes := 0
var _last_note := ""


func _ready() -> void:
	set_process(true)
	_player = AudioStreamPlayer.new()
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = float(LiveStreamScript.RATE_HZ)
	gen.buffer_length = GENERATOR_BUFFER_SEC
	_player.stream = gen
	add_child(_player)


## WIRE ONE STREAM TO THIS SPEAKER. Idempotent per stream object.
func attach(s: RefCounted) -> void:
	stream = s
	s.wants_play.connect(_on_frame)
	s.stream_began.connect(func(_src: String, _id: String): _begin())
	s.stream_ended.connect(func(_src: String, _id: String, _f: int, _g: int): _end())


func _now() -> int:
	return Clock.ns_or_ticks(now_ns)


func _begin() -> void:
	_live += 1
	if _live == 1 and _player != null and not _player.playing:
		_player.play()
		_playback = _player.get_stream_playback() as AudioStreamGeneratorPlayback
		_note("the live speaker is open")


func _end() -> void:
	_live = maxi(0, _live - 1)
	if _live == 0 and _player != null:
		_player.stop()
		_playback = null
		_note("the live speaker is closed after %d frames" % _pushed)


## THE GENERATOR'S OWN BUFFER IS THE PACEMAKER. `drain` is asked for frames only
## while there is somewhere to put them, so a phone that stalls for a frame
## catches up on the next one instead of overrunning the mixer.
func _process(_delta: float) -> void:
	if stream == null:
		return
	if _playback != null and _playback.get_frames_available() < LiveStreamScript.FRAME_SAMPLES:
		return
	stream.drain(_now())


## ONE FRAME OF SIGNED 16-BIT LITTLE-ENDIAN MONO, into the generator. A frame the
## generator has no room for is DROPPED rather than blocked on: this is a live
## wire, and a deck that waited would push the whole stream late forever.
func _on_frame(pcm: PackedByteArray, _seq: int, _silent: bool) -> void:
	if _playback == null:
		return
	var n := pcm.size() / 2
	if _playback.get_frames_available() < n:
		_short_pushes += 1
		return
	for i in n:
		var v := pcm.decode_s16(i * 2)
		var f := float(v) / 32768.0
		_playback.push_frame(Vector2(f, f))
	_pushed += 1


func pushed() -> int:
	return _pushed


func state() -> Dictionary:
	return {"open": _live > 0, "pushed": _pushed, "overruns": _short_pushes,
		"note": _last_note}


func _note(line: String) -> void:
	_last_note = line
	noted.emit(line)
