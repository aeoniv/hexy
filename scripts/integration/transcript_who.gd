extends RefCounted
## (port batch 2) The one constant ix64-hexy scripts/shell/net_wiring.gd reads of
## scripts/ui/transcript.gd (WHO_FAULT, line 59 there). The port has no transcript panel,
## so `m.transcript` stays null and these lines are never written to one.
const WHO_FAULT := "fault"
