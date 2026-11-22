extends RefCounted
## (h2h) The mesh kinds the original lanes take (net_shell's engine calls), as plain strings so
## the one router (Mesh.route_of) reads them without loading the lanes. test_engine_switch checks
## each against its protocol's own constant.
const Spine = preload("res://scripts/logic/floor/spine.gd")
const ALL: PackedStringArray = [
	"chirp", "ready", "arrival", "rave", "clock", "graph",          # chirp_sync / clock_graph
	Spine.RADIO.track_offer, Spine.RADIO.track_want, Spine.RADIO.track_chunk,  # track_pool
	"live_start", "live_frame", "live_stop",                        # live_stream
	"cam_join", "cam_sync", "cam_arm", "cam_start", "cam_stop", "cam_done",  # cam_session
	"session_cmd", "session_ask", "session_state",                  # session_reel
	"cam_pull", "cam_piece",                                        # cam_road
	"peek", "peek_ask",                                             # (b186) peek: Share's look and share
]
