class_name Refusal
extends RefCounted

## HOW A SEAM REFUSES, AND HOW IT LOGS. Refactor R4.
##
## Twelve files carried a `_refuse` and twelve a `_note`, and the shape under
## them was the same: put the line on a signal, print it with the seam's tag in
## front where a field log wants it, and — for a refusal — answer FALSE so the
## caller can write `return _refuse(...)`.
##
## WHAT IS HERE AND WHAT IS DELIBERATELY NOT. The emit-plus-print-plus-false is
## shared; the remembering is not. `_last_line = line` stays at the call site,
## on the line above, because GDScript has no mixins and a static helper cannot
## touch a caller's field — and because the ORDER matters: every original
## assigned before it emitted, so a handler that reads `last_line()` from inside
## the signal still sees the new one. A wrapper that only forwarded
## `sig.emit(line)` was written and then deleted: one line of indirection over a
## builtin is noise, not a collapse. Six `_refuse` bodies that are exactly
## `_say(line); return false` are left alone for the same reason — they already
## delegate, to a mouth only their own class owns.
##
## THE TAG IS THE LOG CONTRACT. `"chirp: "`, `"pulse: "`, `"lens: refused — "`
## and `"chirpsync: "` are grepped off a phone (docs/FIELD.md). They are passed
## as-is and concatenated exactly as `print(tag, line)` did — GDScript's `print`
## joins its arguments with nothing between them, so the bytes are the same.


## SPEAK, AND PRINT IT WITH `tag` IN FRONT. Same bytes on stdout, in the same
## order, as the `print(tag, line)` that sat where this call now sits.
static func say_logged(tag: String, sig: Signal, line: String) -> void:
	print(tag + line)
	sig.emit(line)


## NOTE, WITH A LOG TAG.
static func note_logged(tag: String, sig: Signal, line: String) -> void:
	print(tag + line)
	sig.emit(line)


## A REFUSAL: emit `why` and answer FALSE, so the shape at the call site stays
## `return Refusal.refuse(faulted, why)`.
static func refuse(sig: Signal, why: String) -> bool:
	sig.emit(why)
	return false


## A REFUSAL THAT IS ALSO PRINTED with `tag` in front.
static func refuse_logged(tag: String, sig: Signal, why: String) -> bool:
	print(tag + why)
	sig.emit(why)
	return false
