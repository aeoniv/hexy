class_name SyncManifest
extends RefCounted
## THE SYNC MANIFEST — P18e. What the rig's clock looked like AT THE ARM, frozen,
## so every sidecar of one take tells one story about how well the shutters agreed.
##
## ── WHY THIS IS NOT A LIVE READ ─────────────────────────────────────────────
##
## `CamSession.sync_report` is deliberately never cached: a phone that walks out
## of earshot has lost its clock road, and a panel must show that BEFORE somebody
## presses ARM. That is exactly the wrong law for a record of a take. A number
## re-read at the flush is a number about the moment the encoder finished, not
## about the moment the shutters opened — and on four phones flushing at four
## different instants it is FOUR numbers, four sidecars of one take disagreeing
## about a fact that has only one value.
##
## So the manifest follows `_take_cam`'s law instead: [build] is called ONCE, in
## `CamSession._adopt`, and the dictionary it returns is copied into every
## sidecar of that take unchanged. Same take, same manifest, byte for byte.
##
## ── ONE CLOCK IS THE REFERENCE, AND IT IS NAMED ─────────────────────────────
##
## Every offset here is `reference's clock − this camera's clock`, in
## nanoseconds, which is `CamSession.local_ns`'s sign read the other way round.
## An offset is meaningless without saying what it is FROM, and the phone that
## builds a manifest can only measure roads out of itself — so `reference` is the
## builder's own fabric id, and the entry for the reference carries a zero offset
## because there is no road from a phone to itself.
##
## THE SIDECAR ONLY CARRIES THE RIG HOST'S COPY. Every phone freezes its own —
## it costs nothing and a panel or a log can read it — but the one written to
## disk is the INITIATOR's, whose clock IS the shared clock this take's
## timestamps are already expressed on (`CamSession.start_shared_ns`). Four
## manifests against four different references would be four coordinate systems
## in one folder, the same fault `rig` avoids by being written by slot 0 alone.
##
## ── WHAT IS NOT HERE, AND WILL NOT BE: THE RECONSTRUCTION ───────────────────
##
## A reader arriving at a per-camera sync manifest for a 4D Gaussian-splat rig
## reaches, at exactly this point, for the next step: stream the cameras into a
## solver and watch the splat appear. THIS BUILD REFUSES THAT, and the refusal is
## a ruling rather than an omission (docs/ROADMAP.md, Phase 18, the four
## workloads table):
##
##   * 30–60 Mbit/s PER CAMERA is what 1080p30 costs. Four of them is a quarter
##     of a gigabit crossing a mesh whose whole design budget is one 1472-byte
##     datagram per event, on phone radios, in a room. There is no encoding
##     trick under that number that leaves the footage worth reconstructing.
##   * SPLAT TRAINING IS GPU-HOURS. Not a frame budget that could be trimmed —
##     hours of a desktop card, per take. A handset asked to do it would be a
##     handset that is hot, flat and still not finished when everybody goes home.
##
## SO THE SWARM OWNS THE CAPTURE AND NOTHING ELSE. Footage stays on the phone
## that shot it; the only thing this feature puts on the mesh is a few hundred
## bytes saying WHEN. Reconstruction happens later, off-mesh, on a machine that
## has the watts — and the entire job of this file is to make that later
## reconstruction possible by proving the shutters agreed when nobody can go back
## and check.
##
## PURE. Statics only, no clock, no disk, no oracle — every number arrives as an
## argument, the same law `rig_plan.gd` keeps.

## THE MANIFEST'S OWN VERSION, independent of `CamHaul.SIDECAR_V`, so a field
## added here does not force a sidecar version bump that makes an older reader
## refuse a take it could have read. v1 is the first.
const MANIFEST_V := 1

## The key it rides under, in a sidecar and in a take.json alike. Named once so
## the GDScript writer and the Python reader cannot drift apart on a spelling.
const KEY := "sync_manifest"

## HOW LONG A SHORT ID IS. The same eight characters `CamSession._short` uses for
## every sentence a person reads, and for the same reason: a manifest is a table
## somebody squints at in a log, and sixteen hex characters per row is a table
## nobody can scan. THE JOIN KEY IS `cam`, NOT THIS — `cam` is the slot the
## take's own clips are numbered by, and it is exact.
const ID_CHARS := 8


static func short_id(id: String) -> String:
	return id.substr(0, ID_CHARS) if id.length() > ID_CHARS else id


## ONE CAMERA'S ROW.
##
##   id          the fabric id, shortened — see [ID_CHARS]
##   cam         its slot in the rig, the same number its sidecar's `cam_index`
##               carries and the only exact join key in this table
##   offset_ns   how far this camera's clock ran from the reference's, in
##               NANOSECONDS. Integer on purpose: the rest of this feature does
##               its instant arithmetic in integer nanoseconds
##               (`CamSession.local_ns`) and a float here would be a second,
##               lossier representation of a number that already exists.
##   jitter_ms   how well that offset was measured — the chirp's quadrature sum
##               along whatever road reached this peer (`ClockGraph.via_offset_ms`)
##   age_ms      HOW OLD THAT MEASUREMENT WAS WHEN THE RIG ARMED. -1 for an
##               oracle that does not report one, which is an absence and not a
##               fresh clock. See `CamSession.MAX_CLOCK_AGE_MS`: jitter and age
##               are two axes and a verdict needs both.
##   hops        1 for a road this phone measured itself, more for one composed
##               through somebody else's edges, 0 for the reference itself.
static func entry(id: String, cam: int, offset_ns: int, jitter_ms: float,
		age_ms: int, hops: int) -> Dictionary:
	return {"id": short_id(id), "cam": cam, "offset_ns": offset_ns,
		"jitter_ms": jitter_ms, "age_ms": age_ms, "hops": hops}


## THE ROW FOR THE PHONE THE MANIFEST IS BUILT ON. Zero offset, zero jitter, zero
## age, zero hops — not because its clock is perfect but because it is the ruler,
## and a ruler measures nothing against itself.
static func self_entry(id: String, cam: int) -> Dictionary:
	return entry(id, cam, 0, 0.0, 0, 0)


## THE WHOLE MANIFEST. `rows` are [entry] dictionaries; they are sorted by `cam`
## here rather than trusted in order, because the caller builds them out of a
## Dictionary's keys and a Dictionary's key order is not a promise.
##
## `at_shared_ns` is the arm instant on the reference's clock — the same number
## every sidecar of the take carries as `t_start_shared_ts`. It is repeated here
## so the manifest says WHEN it was frozen without a reader having to trust that
## the file around it belongs to the same take.
static func build(reference: String, at_shared_ns: int, rows: Array,
		max_jitter_ms: float, max_clock_age_ms: int) -> Dictionary:
	var out: Array = []
	for r: Variant in rows:
		if r is Dictionary and (r as Dictionary).has("cam"):
			out.append((r as Dictionary).duplicate())
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["cam"]) < int(b["cam"]))
	return {
		"v": MANIFEST_V,
		"reference": short_id(reference),
		"at_ns": at_shared_ns,
		# THE GATE THAT WAS IN FORCE, carried rather than assumed. A take shot
		# under a different tolerance is a take a reader must judge differently,
		# and a reader that had to guess which build wrote a manifest would be
		# guessing at the one thing the manifest exists to state.
		"gate": {"max_jitter_ms": max_jitter_ms,
			"max_clock_age_ms": max_clock_age_ms},
		"cams": out,
	}


## Junk reads as absence, the way it does on every wire and every sidecar in this
## directory. A manifest of a version this build does not know is absence too:
## reading a v2 with v1's rules would be this file inventing what a field it has
## never seen means.
static func of(d: Variant) -> Dictionary:
	if not (d is Dictionary):
		return {}
	var m := d as Dictionary
	if int(m.get("v", 0)) != MANIFEST_V:
		return {}
	if not (m.get("cams", null) is Array):
		return {}
	# A TABLE WITH NO CAMERAS IN IT IS NOT A TABLE. Every take has at least the
	# phone that shot it, so an empty `cams` is a shape that came from somewhere
	# other than [build] — and writing it into a sidecar would hand a reader a
	# third thing to mean "nobody measured", beside the key being absent.
	if (m["cams"] as Array).is_empty():
		return {}
	if String(m.get("reference", "")) == "":
		return {}
	return m


## ── WHY A RIG WOULD NOT ARM, ROW BY ROW ─────────────────────────────────────
##
## `CamSession.sync_report` already refuses out loud, and it is the gate; this is
## the same verdict read off the FROZEN table instead of off the live oracle, so
## a person holding a take.json a week later can be told which camera was the
## problem in the same words the shoot used.
##
## Returns one sentence per camera that fails, empty for a rig that is good. The
## reference itself is never judged: it is the ruler.
static func refusals(manifest: Dictionary, max_jitter_ms: float,
		max_clock_age_ms: int) -> Array:
	var out: Array = []
	var m := of(manifest)
	if m.is_empty():
		return out
	for row: Variant in (m["cams"] as Array):
		if not (row is Dictionary):
			continue
		var r := row as Dictionary
		var id := String(r.get("id", "?"))
		if id == String(m["reference"]):
			continue
		var jit := float(r.get("jitter_ms", INF))
		var age := int(r.get("age_ms", -1))
		# NO ROAD IS SAID WITH `hops: 0` AND A NEGATIVE JITTER, never with an
		# infinity: `inf` is not a JSON number, and a manifest that could not be
		# serialized would take the whole sidecar down with it.
		if int(r.get("hops", 0)) <= 0 or jit < 0.0 or not is_finite(jit):
			out.append("%s has no clock this rig can trust" % id)
		elif jit > max_jitter_ms:
			out.append("%s's clock is only good to %.1f ms and I need %.1f"
				% [id, jit, max_jitter_ms])
		elif age > max_clock_age_ms:
			out.append("my clock with %s was measured %d minutes ago - chirp again"
				% [id, age / 60_000])
	return out


## THE WORST ROAD IN THE FROZEN TABLE, in milliseconds — what a panel colours and
## what `take.json`'s `sync.max_pairwise_jitter_ms` is filled from. 0.0 for a solo
## take, which has no road at all rather than a perfect one.
static func worst_jitter_ms(manifest: Dictionary) -> float:
	var m := of(manifest)
	if m.is_empty():
		return 0.0
	var worst := 0.0
	for row: Variant in (m["cams"] as Array):
		if not (row is Dictionary):
			continue
		var jit := float((row as Dictionary).get("jitter_ms", 0.0))
		if is_finite(jit) and jit > worst:
			worst = jit
	return worst


## THE OLDEST MEASUREMENT IN IT, in milliseconds, or -1 when nothing reported an
## age. -1 is an absence and it is NOT zero: zero would read as "measured just
## now", which is the one lie an age field can tell.
static func oldest_age_ms(manifest: Dictionary) -> int:
	var m := of(manifest)
	if m.is_empty():
		return -1
	var oldest := -1
	for row: Variant in (m["cams"] as Array):
		if not (row is Dictionary):
			continue
		var age := int((row as Dictionary).get("age_ms", -1))
		if age > oldest:
			oldest = age
	return oldest
