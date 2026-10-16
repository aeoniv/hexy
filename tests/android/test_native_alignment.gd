extends SceneTree
## EVERY NATIVE LIBRARY ALIGNED TO 16 KB PAGES (pv2). The Play Store refuses
## an app that targets Android 15 or newer when a .so inside it has a LOAD
## segment aligned under 16 KB (0x4000): such a library cannot load on a phone
## with 16 KB pages. Two were at 4 KB (pv1's table): MediaPipe tasks-vision
## 0.10.14's libmediapipe_tasks_vision_jni.so (now 0.10.26) and the port's own
## libixmnnjni.so (now built with ANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES).
##
## TWO HALVES.
##   1. The reader on fixtures (runs everywhere): llvm-readelf's program-header
##      table is read, every LOAD line's Align taken; a 0x1000 among 0x4000s
##      fails, a table with no LOAD line is not a pass.
##   2. The built APK (HEXY_APK, or build/android/last_apk.txt): every
##      lib/<abi>/*.so is copied out to this test's scratch folder and its ELF
##      program headers read directly; each LOAD Align must be at least 0x4000. And
##      zipalign -c -P 16: each uncompressed .so starts on a 16 KB boundary
##      inside the APK. No APK or no zipalign is a SKIP line, and a FAIL
##      when HEXY_REQUIRE_MERGED=1 (tools/android/export_apk.sh runs it so).

const Scratch := preload("res://tests/support/scratch.gd")
const LAST_APK := "res://build/android/last_apk.txt"
## The page size the Play Store asks for, in bytes.
const PAGE := 16384

## llvm-readelf -lW's program headers of a 16 KB library (libc++_shared.so, NDK 27).
const FIXTURE_16K := """
Elf file type is DYN (Shared object file)
Entry point 0x0
There are 10 program headers, starting at offset 64

Program Headers:
  Type           Offset   VirtAddr           PhysAddr           FileSiz  MemSiz   Flg Align
  PHDR           0x000040 0x0000000000000040 0x0000000000000040 0x000230 0x000230 R   0x8
  LOAD           0x000000 0x0000000000000000 0x0000000000000000 0x0a1b8c 0x0a1b8c R   0x4000
  LOAD           0x0a1b90 0x00000000000a5b90 0x00000000000a5b90 0x13e3a0 0x13e3a0 R E 0x4000
  LOAD           0x1dff30 0x00000000001e7f30 0x00000000001e7f30 0x00a5c8 0x00a5c8 RW  0x4000
  LOAD           0x1ea4f8 0x00000000001f64f8 0x00000000001f64f8 0x0001f8 0x0130b8 RW  0x4000
  DYNAMIC        0x1e83a0 0x00000000001f03a0 0x00000000001f03a0 0x0001d0 0x0001d0 RW  0x8
  GNU_RELRO      0x1dff30 0x00000000001e7f30 0x00000000001e7f30 0x00a5c8 0x00c0d0 R   0x1
  GNU_EH_FRAME   0x08f5a4 0x000000000008f5a4 0x000000000008f5a4 0x0034c4 0x0034c4 R   0x4
  GNU_STACK      0x000000 0x0000000000000000 0x0000000000000000 0x000000 0x000000 RW  0x0
  NOTE           0x000270 0x0000000000000270 0x0000000000000270 0x000098 0x000098 R   0x4
"""

var _fails := 0
var _checks := 0
var _scratch := ""


func check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("PASS: ", what)
	else:
		_fails += 1
		print("FAIL: ", what)


func _initialize() -> void:
	print("\n--- NATIVE LIBRARIES ALIGNED TO 16 KB (pv2) ---")
	_reader_on_fixtures()
	_elf_reader_on_fixtures()
	_apk_half()
	print("--- %d checks, %d failures ---" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)


## The Align of every LOAD line of `llvm-readelf -lW` output.
static func load_aligns(text: String) -> PackedInt64Array:
	var out: PackedInt64Array = PackedInt64Array()
	for raw in text.split("\n"):
		var parts: PackedStringArray = String(raw).strip_edges().split(" ", false)
		if parts.size() < 2 or parts[0] != "LOAD":
			continue
		var a: String = parts[parts.size() - 1]
		if a.begins_with("0x") and a.substr(2).is_valid_hex_number(false):
			out.append(a.substr(2).hex_to_int())
		else:
			out.append(-1)
	return out


## The smallest LOAD alignment of a program-header table; -1 when it has none.
static func min_load_align(text: String) -> int:
	var aligns := load_aligns(text)
	if aligns.is_empty():
		return -1
	var m: int = aligns[0]
	for a in aligns:
		m = mini(m, a)
	return m


func _reader_on_fixtures() -> void:
	print("--- the reader on fixtures ---")
	check(load_aligns(FIXTURE_16K) == PackedInt64Array([0x4000, 0x4000, 0x4000, 0x4000]),
		"the four LOAD lines of a 16 KB library read as 0x4000 each (%s)" % str(load_aligns(FIXTURE_16K)))
	check(min_load_align(FIXTURE_16K) >= PAGE, "a library whose LOAD segments are all 0x4000 passes")
	var one_4k := FIXTURE_16K.replace("0x13e3a0 0x13e3a0 R E 0x4000", "0x13e3a0 0x13e3a0 R E 0x1000")
	check(min_load_align(one_4k) == 0x1000 and min_load_align(one_4k) < PAGE,
		"control: one LOAD segment at 0x1000 among 0x4000s fails the library (%d)" % min_load_align(one_4k))
	var no_load := FIXTURE_16K.replace("  LOAD ", "  NOTLOAD ")
	check(min_load_align(no_load) == -1, "control: a table with no LOAD line is not a pass")
	check(min_load_align("") == -1, "control: no output at all is not a pass")


## Android ELF32 / ELF64 are little-endian. Read every PT_LOAD's p_align;
## a malformed header, missing table or unsupported encoding is unread, not a pass.
static func min_elf_load_align(data: PackedByteArray) -> int:
	if data.size() < 52 or data.slice(0, 4) != PackedByteArray([0x7f, 0x45, 0x4c, 0x46]):
		return -1
	if data[4] not in [1, 2] or data[5] != 1 or data[6] != 1:
		return -1
	var wide: bool = data[4] == 2
	var header_size: int = 64 if wide else 52
	if data.size() < header_size:
		return -1
	var offset: int = data.decode_u64(32) if wide else data.decode_u32(28)
	var stride: int = data.decode_u16(54 if wide else 42)
	var count: int = data.decode_u16(56 if wide else 44)
	if offset < header_size or offset > data.size() or stride < (56 if wide else 32) or count == 0 or count == 0xffff:
		return -1
	if count * stride > data.size() - offset:
		return -1
	var smallest: int = -1
	for i in range(count):
		var at: int = offset + i * stride
		if data.decode_u32(at) != 1:
			continue
		var align: int = data.decode_u64(at + 48) if wide else data.decode_u32(at + 28)
		if align <= 0 or (align & (align - 1)) != 0:
			return -1
		smallest = align if smallest < 0 else mini(smallest, align)
	return smallest


## Two independent ELF header fixtures, each with LOAD alignments 64 KB and
## 16 KB. Controls change the later LOAD so reading only the first cannot pass.
func _elf_reader_on_fixtures() -> void:
	var elf32: PackedByteArray = ("7f454c46010101000000000000000000030028000100000000000000340000000000000000000000340020000200000000000000"
		+ "01000000000000000000000000000000000000000000000005000000000001000100000000000000000000000000000000000000000000000500000000400000").hex_decode()
	var elf64: PackedByteArray = ("7f454c460201010000000000000000000300b7000100000000000000000000004000000000000000000000000000000000000000400038000200000000000000"
		+ "01000000050000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000100000000000100000005000000000000000000000000000000000000000000000000000000000000000000000000000000000000000040000000000000").hex_decode()
	for row: Array in [[elf32, 52, 32, 28], [elf64, 64, 56, 48]]:
		var data: PackedByteArray = row[0]
		var header: int = row[1]
		var stride: int = row[2]
		var alignment_at: int = header + stride + int(row[3])
		check(min_elf_load_align(data) == PAGE, "ELF%d reads the smaller of both LOAD alignments" % (32 if header == 52 else 64))
		var low: PackedByteArray = data.duplicate()
		low.encode_u32(alignment_at, 0x1000)
		check(min_elf_load_align(low) == 0x1000, "ELF later 4 KB LOAD fails despite the first 64 KB LOAD")
		check(min_elf_load_align(data.slice(0, data.size() - 1)) == -1, "ELF truncated program table is unread")
		var none: PackedByteArray = data.duplicate()
		none.encode_u32(header, 4)
		none.encode_u32(header + stride, 4)
		check(min_elf_load_align(none) == -1, "ELF with no LOAD is unread")
		var invalid: PackedByteArray = data.duplicate()
		invalid.encode_u32(alignment_at, 0x5000)
		check(min_elf_load_align(invalid) == -1, "ELF non-power-of-two alignment is unread")
	for index in [0, 4, 5, 6]:
		var invalid: PackedByteArray = elf64.duplicate()
		invalid[index] = 0
		check(min_elf_load_align(invalid) == -1, "ELF invalid magic, class, endian or version is unread (%d)" % index)
	var outside: PackedByteArray = elf64.duplicate()
	outside.encode_u64(32, 0x7fffffffffffffff)
	check(min_elf_load_align(outside) == -1 and min_elf_load_align(PackedByteArray()) == -1, "ELF outside table and empty data are unread")


func _apk_half() -> void:
	print("--- the built APK ---")
	var required := OS.get_environment("HEXY_REQUIRE_MERGED") == "1"
	var apk := OS.get_environment("HEXY_APK")
	if apk == "" and FileAccess.file_exists(LAST_APK):
		apk = FileAccess.get_file_as_string(LAST_APK).strip_edges()
	if apk == "" or not FileAccess.file_exists(apk):
		_absent(required, "an APK to read (HEXY_APK or build/android/last_apk.txt): '%s'" % apk)
		return
	print("reading ELF program headers in %s" % apk)
	var zip := ZIPReader.new()
	if zip.open(apk) != OK:
		check(false, "the APK opens as a zip: %s" % apk)
		return
	var libs: PackedStringArray = PackedStringArray()
	for name in zip.get_files():
		var n := String(name)
		if n.begins_with("lib/") and n.ends_with(".so"):
			libs.append(n)
	libs.sort()
	check(not libs.is_empty(), "the APK carries native libraries (%d)" % libs.size())
	_scratch = Scratch.make("native_alignment")
	check(_scratch != "" and Scratch.outside_user_folder(_scratch),
		"the libraries are copied out to a scratch folder outside the Godot user folder (%s)" % _scratch)
	if _scratch == "":
		zip.close()
		return
	var under: PackedStringArray = PackedStringArray()
	for n in libs:
		var tmp := _scratch.path_join(n.replace("/", "_"))
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		f.store_buffer(zip.read_file(n))
		f.close()
		var align: int = min_elf_load_align(FileAccess.get_file_as_bytes(tmp))
		print("  %-60s LOAD align %s" % [n, ("0x%x" % align) if align >= 0 else "unread"])
		if align < PAGE:
			under.append("%s (%s)" % [n, ("0x%x" % align) if align >= 0 else "unread"])
		DirAccess.remove_absolute(tmp)
	zip.close()
	check(under.is_empty(), "every .so in the APK has each LOAD segment aligned to 16 KB or more %s" % ("" if under.is_empty() else str(under)))
	_zip_offsets(apk, required)
	check(Scratch.remove(_scratch), "the scratch folder is removed again (%s)" % _scratch)


## zipalign -c -P 16 4: each uncompressed .so begins on a 16 KB boundary.
func _zip_offsets(apk: String, required: bool) -> void:
	var zipalign := _build_tool("zipalign")
	if zipalign == "":
		_absent(required, "zipalign (ANDROID_HOME/build-tools/<version>)")
		return
	var out: Array = []
	var code := OS.execute(zipalign, ["-c", "-P", "16", "4", apk], out, true)
	check(code == 0, "zipalign -c -P 16 4: the libraries start on 16 KB boundaries inside the APK (exit %d%s)" % [code,
		"" if code == 0 else ": " + "".join(out).strip_edges().right(400)])


func _absent(required: bool, what: String) -> void:
	if required:
		check(false, what + " (HEXY_REQUIRE_MERGED=1)")
	else:
		print("SKIP: no %s on this machine; tools/android/export_apk.sh runs this file against the APK it builds" % what)


static func _exe(name: String) -> String:
	return name + (".exe" if OS.get_name() == "Windows" else "")


## The newest build-tools' `name`. "" when none is there.
static func _build_tool(name: String) -> String:
	var sdk := _sdk()
	if sdk == "":
		return ""
	var bt := sdk.path_join("build-tools")
	var vs: PackedStringArray = DirAccess.get_directories_at(bt)
	vs.sort()
	vs.reverse()
	for v in vs:
		var p := bt.path_join(v).path_join(_exe(name))
		if FileAccess.file_exists(p):
			return p
	return ""


static func _sdk() -> String:
	for v in ["ANDROID_HOME", "ANDROID_SDK_ROOT"]:
		if OS.get_environment(v) != "":
			return OS.get_environment(v).replace("\\", "/")
	return ""
