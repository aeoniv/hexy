extends RefCounted
## THE MESH FACADE the ring calls. Today: share() only, and it reports absent.
##
## CONTRACT GAPS (sdlc/hexy/design/contracts.json, the Mesh corner), recorded
## here so nobody reads them as done:
##   - Mesh.peers() -> [{id, bearing, ring, hexagram}]   NEW, NOT IMPLEMENTED.
##     The ported Wmn.peers() (wmn.gd) answers its own row shape
##     ({who, bits, moving, body, cls, heading_rad, phase, stage, lines, ...});
##     no facade maps it yet, and bearing needs heading + ecoloc (senses).
##   - Mesh.send(event) -> {id, pending}                 NEW, NOT IMPLEMENTED.
##     MeshFabric.emit_event returns the envelope it put on the air and keeps
##     no delivery state; Wmn.send_skill_record returns true right after the
##     emit, which says "handed to the transport", never "received".
##   - The invariant "pending stays pending until received": any facade built
##     on these must keep `pending` true until an ack / received event from the
##     peer arrives (nothing in the ported mesh emits one yet) -- never flip it
##     on emit.
## The mesh is never started from here or from the ring: the shell starts it
## only from an explicit user action (see the header of hand_ins.gd).

func share(_event: Dictionary) -> Dictionary:
	return {"available": false, "sent": false, "peers": null, "reason": "mesh unavailable"}
