class_name Dyad
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")

## The two six-bit figures share one stable 12-bit index.
const LINE_NAMES: Array[String] = Spine.LINE_TITLES


static func hypergram_index(a: int, b: int) -> int:
	return ((a & 63) << 6) | (b & 63)
