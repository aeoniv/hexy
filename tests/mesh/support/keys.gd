extends RefCounted
## TEST KEYS (step B6). Every Hexy in a test signs with a key of its own, and
## its id is that key's SHA-256. Making an RSA-2048 key takes about a second,
## so the tests read eight made once with openssl and kept beside this file
## (tests/mesh/fixtures/keys/k0.pem .. k7.pem). They are test keys: no install
## ever holds one (the app makes its own, Ledger.load_or_mint_key).
##
## isolate(tag) points the two install files a Wmn may touch (the identity
## file and the install key) at a scratch folder outside the Godot user
## folder (tests/support/scratch.gd), so no test writes user://.

const Scratch := preload("res://tests/support/scratch.gd")
const IdentityScript := preload("res://scripts/logic/mesh/identity.gd")
const DIR := "res://tests/mesh/fixtures/keys/"
const COUNT := 8

static var _cache: Dictionary = {}


## Test key number `i` (0..7).
static func key(i: int) -> CryptoKey:
	if _cache.has(i):
		return _cache[i]
	var k := CryptoKey.new()
	if k.load(DIR + "k%d.pem" % i) != OK:
		return null
	_cache[i] = k
	return k


## A scratch folder for this test, with the identity file and the install key
## pointed into it. "" when it could not be made.
static func isolate(tag: String) -> String:
	var dir: String = Scratch.make(tag)
	if dir == "":
		return ""
	IdentityScript.config_path = dir.path_join("identity.cfg")
	Ledger.key_path = dir.path_join("device_key.pem")
	return dir


## Puts the two paths back and removes the folder.
static func release(dir: String) -> void:
	IdentityScript.config_path = IdentityScript.CONFIG_PATH
	Ledger.key_path = Ledger.KEY_PATH
	if dir != "":
		Scratch.remove(dir)
