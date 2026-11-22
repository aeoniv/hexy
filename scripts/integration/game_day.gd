extends RefCounted
## (b186) the local day of an instant, through the one Clock: handed to q6/progress.gd.

static func local(ms: int) -> String:
	return Clock.the().local_date_of(ms)
