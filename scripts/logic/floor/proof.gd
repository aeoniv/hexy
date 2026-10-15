extends RefCounted
## THE PROOF LINE (build f1): the one line a phone prints when an act crosses
## (or is refused), so the harness can read both phones' logs side by side:
##   hexy proof: <act> <peer8> <detail>
## act     a short name with no space ("chat_send", "chat_heard", ...)
## peer8   the first 8 characters of the other Hexy's id, "-" when there is none
## detail  one line, at most 120 characters; a run of 32 or more key-like
##         characters is replaced (a key or a token is never printed)
##
## THE FLOOR: it loads nothing, so any layer may load it (tests/test_layers.gd).

const PREFIX: String = "hexy proof: "
const DETAIL_MAX: int = 120
const PEER_CHARS: int = 8
## A run this long of base64 / hex / url-safe characters could be a key or a token.
const SECRET_RUN: int = 32

static var _secret: RegEx = null


## The first 8 characters of a peer id, "-" with none.
static func peer8(peer: String) -> String:
	var p: String = peer.strip_edges()
	return "-" if p == "" else p.substr(0, PEER_CHARS)


## The detail as one clean line of at most DETAIL_MAX characters.
static func clean(detail: String) -> String:
	if _secret == null:
		_secret = RegEx.create_from_string("[A-Za-z0-9+/=_-]{%d,}" % SECRET_RUN)
	var d: String = detail.replace("\r", " ").replace("\n", " ").replace("\t", " ")
	d = _secret.sub(d, "[hidden]", true)
	d = d.strip_edges()
	return d if d.length() <= DETAIL_MAX else d.substr(0, DETAIL_MAX)


## The line itself: "hexy proof: <act> <peer8> <detail>".
static func line(act: String, peer: String, detail: String) -> String:
	var a: String = act.strip_edges().replace(" ", "_")
	return PREFIX + (a if a != "" else "-") + " " + peer8(peer) + " " + clean(detail)


## Print the line (the log road the harness reads) and return it.
static func say(act: String, peer: String, detail: String) -> String:
	var l: String = line(act, peer, detail)
	print(l)
	return l
