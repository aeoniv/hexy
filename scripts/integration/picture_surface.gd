extends CanvasLayer
## THE CAMERA IS THE BACKGROUND — one surface, three producers, and no second
## place a picture can be on the glass.
##
## THE LAW THIS FILE IS HALF OF (docs/SURFACE.md):
##
##   One screen. The camera is its background. Everything else is an overlay.
##
## WHAT IT REPLACES. There were two surfaces drawing camera pixels and they knew
## nothing about each other: `preview_view.gd`, a bare TextureRect on layer 5
## carrying `IxFinder`'s back-camera JPEGs, and `lens_view.gd`'s `_room`
## TextureRect on layer 6 carrying ARCore's RGBA. Each owned its own staleness
## clock, its own stretch mode and its own idea of when to be visible, and
## whichever happened to be visible on top won. A third producer — the front
## camera, which did not exist until `IxBody.face_frame` — would have been a
## third. So there is one, at the bottom of everything, and the question "what
## is the camera showing" has one answer read off one node.
##
## ── THE PRODUCERS, IN PRIORITY ORDER ─────────────────────────────────────────
##
##   1. [LENS]  `IxLens.lens_frame` — RGBA8, tightly packed, already cropped and
##              rotated to the glass by ARCore. Highest because an AR session
##              OWNS the camera: while it is up, nothing else has one.
##   2. [FACE]  `IxBody.face_frame` — a JPEG off the FRONT lens. MIRRORED, and
##              the mirroring is this file's job rather than the plugin's: it is
##              a display convention, no number leaves here, and a phone that
##              did not mirror its own front camera would read as broken.
##   3. [BACK]  `IxBody.preview_frame` — a JPEG off the BACK lens, IxFinder's.
##
## ONE AT A TIME, ALWAYS. A producer that pushes a frame while a higher one is
## live is DROPPED — not queued, not blended, not switched to. The rule is not
## politeness: two lanes cannot hold two lenses on most of these phones anyway,
## so a lower producer still delivering while a higher one is live is a stale
## frame from a camera that has already been taken away.
##
## ── WHAT NEVER HAPPENS TO THESE BYTES ────────────────────────────────────────
##
## They are decoded into a texture and dropped. Never stored, never named, never
## written to disk, never handed to a model, never sent to a peer. That was
## `preview_view.gd`'s promise and `lens_view.gd`'s in the same words, and
## collapsing the two surfaces into one collapses the promise into one place
## too.
##
## THIS FILE CANNOT OPEN A CAMERA. It decides whether pixels are DRAWN, never
## whether they are taken. Frames exist only while a lane holds a lens through
## the broker.
##
## ── AND WHEN THERE IS NO PICTURE, THERE ARE WORDS ────────────────────────────
##
## Owner, 2026-09-04, after a field test: "nothing hidden, no permission
## silently off, no dark states — everything explicit and on."
##
## The glass went black and stayed black for a whole minute. Nothing was broken:
## a room take had ARMED, the rig SEIZES every device (`broker.gd`, SEIZES), the
## front lens came off the room's hold, and this surface — correctly — took its
## picture down. A surface with no producer used to be an invisible TextureRect,
## which is the same pixels as a crashed app, a lens that failed to bind, a
## consent somebody switched off last week, and a phone that is simply idle.
## Four different facts, one black rectangle, no way to tell them apart.
##
## SO A SURFACE WITH NO PRODUCER DRAWS A STATE CARD INSTEAD, ALWAYS, and never
## nothing. [words_for] is the ONE place those sentences are written — pure,
## static, and fed the broker's own `holder_of`/`reason_of`/`why_not` plus the
## consent switch and the take's countdown. One implementation, so a new caller
## cannot invent a fifth wording for the black screen, and so a test can assert
## that the four causes read differently.

## THE CARD'S SENTENCES. Format strings, so the suite reads what a person reads.
const SAY_RECORDING := "recording - the take has the camera - %d:%02d"
const SAY_RECORDING_OPEN := "recording - the take has the camera"
const SAY_CONSENT_OFF := "camera off - %s consent is off"
const SAY_HOLDER := "%s has the camera"
const SAY_HOLDER_WHY := "%s has the camera - %s"
const SAY_NOTHING := "no camera open"

## The picture changed hands, or went away. `who` is one of the three producer
## names or "" for nothing. The panel and the transcript read this.
signal source_changed(who: String)

## THE THREE, most-privileged first. The order of this array IS the priority.
const LENS := "lens"
const FACE := "face"
const BACK := "back"
const PRODUCERS := [LENS, FACE, BACK]

## How long a picture stays on the glass with nothing replacing it before it is
## taken down. Half a second — fifteen camera frames, or five previews. A still
## of a room the person has walked out of is a lie the same size as any other.
const STALE_MS := 500

## BENEATH EVERYTHING. The overlay stack is 8, the ask sheet 10, the bar 15.
## Four rather than five so the number itself says "under the old preview layer"
## to anyone reading a diff of this change.
const LAYER := 4

## WHICH PRODUCERS ARE DRAWN MIRRORED. Only the front lens: a person watching
## themselves expects a mirror, and every other camera is pointed at the world,
## where mirroring would be a lie about which way to turn.
const MIRRORED := {FACE: true}

## How wide the state card's sentence is allowed to be, in pixels. Wide enough
## for the longest sentence `words_for` can produce to sit on two or three
## lines on a phone, narrow enough not to run under the bar on a Fold's inner
## screen. Any real number would have fixed the one-letter column; this one is
## also readable.
const CARD_W := 520.0

var _view: TextureRect = null
var _who := ""
var _image: Image = null
var _w := 0
var _h := 0
var _frames := 0
var _last_ms := -1
## Per-producer frame counts, for the panel. A producer at zero after a minute
## is a lane nobody switched on or a signal nobody connected.
var _counts := {LENS: 0, FACE: 0, BACK: 0}
## The card, and the sentence on it. The sentence is never empty — [words_for]
## has a final answer for every shape of fact, including the empty one.
var _card: CenterContainer = null
var _card_label: Label = null
var _words := SAY_NOTHING
## HAS ANYBODY ASKED FOR A PICTURE? The card explains the ABSENCE of one, and an
## absence is only worth explaining to somebody who wanted one. False until a
## camera door opens; see [method want].
var _wanted := false
## The glass the picture is confined to; see [method fit].
var _glass := Rect2()


func _init() -> void:
	name = "PictureSurface"
	layer = LAYER

	_view = TextureRect.new()
	_view.name = "Picture"
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	# NOTHING HERE EATS A TOUCH. This is a background; every control in the app
	# is above it, and a Control defaults to MOUSE_FILTER_STOP, which would have
	# swallowed the whole screen.
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_view.visible = false
	add_child(_view)

	# THE CARD. Centred and sized to its own text — NOT a full-rect fill, which
	# is the very shape (`body_deck.gd`'s opening `draw_rect`) that made the
	# black screen in the first place. It eats no touches for the same reason
	# the picture does not: the way out of every state named here is a button
	# on the bar above.
	_card = CenterContainer.new()
	_card.name = "StateCard"
	_card.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_label = Label.new()
	_card_label.name = "Words"
	_card_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# A WIDTH, OR THE WORDS COME OUT ONE LETTER PER LINE (field, 2026-09-07:
	# "no camera open" drew as a vertical column of ten letters down the middle
	# of the stage). A CenterContainer sizes its child to the child's MINIMUM
	# size, and an autowrapping Label's minimum width is one character — so
	# "wrap to fit" and "fit" agreed on a one-character column and both were
	# satisfied. The fix is to say how wide the card is allowed to be; wrapping
	# then means what it looks like it means.
	_card_label.custom_minimum_size = Vector2(CARD_W, 0.0)
	_card_label.text = _words
	_card.add_child(_card_label)
	add_child(_card)
	# NOT VISIBLE UNTIL A PICTURE IS ACTUALLY WANTED — see `want()`. It used to
	# start visible and stay visible for as long as no producer was drawing,
	# which is the whole time on a phone whose owner never opened a camera
	# door: "no camera open" sat over the creature stage permanently, telling
	# somebody who had not asked for a camera that they had not got one.
	_card.visible = false


# ── the words ────────────────────────────────────────────────────────────────


## THE ONE PLACE THE BLACK SCREEN IS EXPLAINED. Pure and static, so the whole
## policy is assertable with no camera, no broker and no clock.
##
## `fact` is read off the broker and the consent store by whoever ticks this
## surface, and every key is optional:
##
##   holder       who has the lens right now (`broker.holder_of`), "" for free
##   reason       the name on that claim (`broker.reason_of`), "" for none
##   why          the broker's own refusal (`broker.why_not`), "" for a clear road
##   consent_off  the name of a consent switch that is DOWN and blocking, ""
##   take_left_ms milliseconds left in a running take, negative for no take
##
## THE ORDER IS THE ORDER A PERSON WOULD ASK IN. A take is the loudest thing
## that can be happening and it is finite, so it is first and it carries its
## countdown; a switch somebody threw is next, because it is the only cause on
## this list that a person fixes by changing their mind; then the arbiter's own
## sentence; then the bare holder; and last the honest "nothing is open", which
## is a state and not a failure.
static func words_for(fact: Dictionary) -> String:
	var holder := String(fact.get("holder", ""))
	var left := int(fact.get("take_left_ms", -1))
	if holder == "rig" or left >= 0:
		if left < 0:
			return SAY_RECORDING_OPEN
		var secs := int(ceil(float(left) / 1000.0))
		return SAY_RECORDING % [secs / 60, secs % 60]
	var off := String(fact.get("consent_off", ""))
	if off != "":
		return SAY_CONSENT_OFF % off.to_upper()
	var why := String(fact.get("why", ""))
	if why != "":
		return why
	if holder != "":
		var reason := String(fact.get("reason", ""))
		return SAY_HOLDER_WHY % [holder, reason] if reason != "" \
			else SAY_HOLDER % holder
	return SAY_NOTHING


## TELL THE GLASS WHAT IS TRUE. Called from main.gd's one clock beside [tick];
## it draws nothing on its own — the card is shown exactly while no producer
## has the surface, and this only decides what it says.
func tell(fact: Dictionary) -> void:
	say(words_for(fact))


## THE SAME, PRE-WORDED. For the one caller that already has the sentence — the
## room's overlay, which says the identical thing over its frozen skeleton — so
## the two cannot drift apart. An empty sentence is refused rather than shown:
## a blank card is the black screen with extra steps.
func say(words: String) -> void:
	if words == "":
		words = SAY_NOTHING
	if _words == words:
		return
	_words = words
	if _card_label != null:
		_card_label.text = _words


func card_words() -> String:
	return _words


## Is the card the thing on the glass? True exactly when no producer is drawing.
func card_showing() -> bool:
	return _card != null and _card.visible


## A CAMERA DOOR OPENED, OR SHUT. While one is open this surface is the thing a
## person is looking at, so a frameless moment needs the sentence that says why;
## while none is, the surface is not on stage at all and the sentence is noise
## over the creature.
##
## THIS IS THE HALF THE "no dark states" ruling did not have. The ruling says a
## black rectangle must never be left unexplained, and it is right — but the
## card was made unconditional, which turned "explain the dark" into "announce
## the absence of a camera to everyone, forever". Both halves are the same
## rule: SAY WHY THE PICTURE IS MISSING, TO WHOEVER ASKED FOR ONE.
func want(on: bool) -> void:
	if _wanted == on:
		return
	_wanted = on
	_sync_card()


## Is a picture wanted right now?
func wanted() -> bool:
	return _wanted


## ── THE GLASS IS NOT THE WHOLE VIEWPORT (field, 2026-09-07) ─────────────────
##
## `[ body ]` put the front lens on the screen and the front lens covered the
## app: the preview was anchored full-rect, so a face filled the transcript,
## the things tray and the strip behind the bar, and the only parts of the app
## still visible were the opaque panels sitting on top of it. Evidence:
## `walk_R9WT200BA8F_09_body.png` — a shoulder behind every row of the tray.
##
## THE PICTURE BELONGS WHERE THE CREATURE STANDS. `visitor_stage.stage_rect()`
## is already the app's one answer to "how much glass is left above whatever
## the trays have stacked at the bottom" — the characters are placed by it, the
## radar is placed by it, and a camera image is the same kind of thing: it is
## the room the creature is standing in, not a wallpaper for the controls.
##
## Whoever ticks this surface passes the rect every frame, so a door that grows
## the tray shrinks the picture in the same frame the stage shrinks. A zero or
## negative rect is ignored rather than obeyed: the one frame between a resize
## and a layout pass must not blank the glass.
func fit(r: Rect2) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	_glass = r
	for n: Control in [_view, _card]:
		if n == null:
			continue
		n.set_anchors_preset(Control.PRESET_TOP_LEFT)
		n.position = r.position
		n.size = r.size


## The rect the picture is currently confined to. Zero until somebody has said.
func glass() -> Rect2:
	return _glass


func _sync_card() -> void:
	if _card != null:
		_card.visible = _wanted and _who == ""


# ── who may draw ─────────────────────────────────────────────────────────────


static func rank_of(who: String) -> int:
	## Lower is better. An unknown producer is worse than every known one, never
	## better: a name nobody decided about must not be able to take the glass
	## away from one somebody did.
	var i := PRODUCERS.find(who)
	return i if i >= 0 else PRODUCERS.size()


## May `who` put a frame up right now? True when nothing is showing, when it is
## already the one showing, or when it outranks whoever is. Pure, so the whole
## policy is assertable with no texture and no camera.
static func may_draw(current: String, who: String) -> bool:
	if current == "" or current == who:
		return true
	return rank_of(who) < rank_of(current)


## Who is on the glass. "" for nothing.
func source() -> String:
	return _who


func showing() -> bool:
	return _view != null and _view.visible


# ── the pictures ─────────────────────────────────────────────────────────────


## ONE ARCORE FRAME: tightly packed RGBA8, top row first, the shape
## `IxLens.lens_frame` sends. Returns whether it went up.
##
## EDGE TO EDGE rather than covered, and only for this producer: ARCore has
## ALREADY cropped and rotated this frame to the glass, and cropping it again
## here would slide every arrow the overlay draws over it sideways. That
## alignment is the thing the whole AR feature is judged on.
func show_lens(bytes: PackedByteArray, w: int, h: int, now_ms: int = -1) -> bool:
	if not may_draw(_who, LENS):
		return false
	if w <= 0 or h <= 0 or bytes.size() != w * h * 4:
		return false
	if _image == null or _w != w or _h != h or _who != LENS:
		_image = Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, bytes)
		_w = w
		_h = h
		_view.texture = ImageTexture.create_from_image(_image)
	else:
		# CREATED ONCE, UPDATED AFTERWARDS. Thirty allocations a second of a
		# 900 KB image is the frame the room is drawn on handed to the collector.
		_image.set_data(w, h, false, Image.FORMAT_RGBA8, bytes)
		(_view.texture as ImageTexture).update(_image)
	_view.stretch_mode = TextureRect.STRETCH_SCALE
	_took(LENS, now_ms)
	return true


## ONE JPEG, from the front lens or the back one. Returns whether it went up.
## A blob that does not decode is dropped in silence: a fault sentence about a
## compression is the app complaining at somebody who cannot act on it.
func show_jpeg(who: String, bytes: PackedByteArray, now_ms: int = -1) -> bool:
	if who != FACE and who != BACK:
		return false
	if not may_draw(_who, who):
		return false
	if bytes.is_empty():
		return false
	var img := Image.new()
	if img.load_jpg_from_buffer(bytes) != OK or img.is_empty():
		return false
	_image = img
	_w = img.get_width()
	_h = img.get_height()
	if _view.texture == null or not (_view.texture is ImageTexture) \
			or (_view.texture as ImageTexture).get_size() != Vector2(_w, _h):
		_view.texture = ImageTexture.create_from_image(_image)
	else:
		(_view.texture as ImageTexture).update(_image)
	# A phone is tall and a camera frame is not. Covering crops the edges rather
	# than squashing what is in the middle, and a squashed room is harder to
	# recognise than a cropped one.
	_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_took(who, now_ms)
	return true


func _took(who: String, now_ms: int) -> void:
	# THE MIRROR, and it is one flag on the node rather than a flip of the
	# pixels: flipping bytes would cost a copy per frame to say the same thing.
	_view.flip_h = bool(MIRRORED.get(who, false))
	_view.visible = true
	_frames += 1
	_counts[who] = int(_counts.get(who, 0)) + 1
	_last_ms = now_ms if now_ms >= 0 else Time.get_ticks_msec()
	if _who != who:
		_who = who
		source_changed.emit(_who)
	_sync_card()


## A STREAM THAT STOPPED TAKES ITS PICTURE DOWN. Driven from main.gd's one
## clock, like every other tick in this app.
func tick(now_ms: int) -> void:
	if _who == "" or _last_ms < 0:
		return
	if now_ms - _last_ms > STALE_MS:
		clear()


## TAKE IT DOWN AND FORGET IT. Not merely hidden: a frame left in the texture is
## a photograph of a room, held after the lane that took it let go, and this
## file's whole promise is that nothing is kept.
func clear() -> void:
	_view.visible = false
	_view.texture = null
	_view.flip_h = false
	_image = null
	_w = 0
	_h = 0
	_last_ms = -1
	if _who != "":
		_who = ""
		source_changed.emit("")
	# THE CARD COMES UP IN THE SAME BREATH THE PICTURE GOES DOWN. Not a frame
	# later and not on the next tick: one frame of unexplained black is the
	# whole defect, only shorter.
	_sync_card()


## A NAMED PRODUCER LETTING GO. Ignored when somebody else has the glass — a
## lane that lost the camera to a better claim must not be able to blank the
## picture the winner is drawing.
func release(who: String) -> void:
	if _who == who:
		clear()


func frames() -> int:
	return _frames


func frames_from(who: String) -> int:
	return int(_counts.get(who, 0))


func frame_size() -> Vector2i:
	return Vector2i(_w, _h)


func mirrored() -> bool:
	return _view != null and _view.flip_h


func stale(now_ms: int = -1) -> bool:
	if _who == "" or _last_ms < 0:
		return true
	var now := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	return now - _last_ms > STALE_MS


## One line for the instrument panel.
func line() -> String:
	if _who == "":
		# THE CARD'S OWN SENTENCE IS THE PANEL ROW. A row that said only
		# `nothing` while the glass said `recording - 0:42` would be two
		# instruments disagreeing about the same camera.
		return "picture  nothing  ·  %s" % _words
	return "picture  %s  %dx%d%s  ·  %d frames  ·  %s" % [_who, _w, _h,
		"  mirrored" if mirrored() else "", _frames,
		"stale" if stale() else "live"]
