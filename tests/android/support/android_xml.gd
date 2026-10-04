extends RefCounted
## A small reader for Android manifests (build-order step B2): every element
## with its attributes and its parent chain, so a test can read ATTRIBUTES and
## not only names (one capped attribute, maxSdkVersion on FINE location, hid
## the whole place sense of the first prototype: ix64-hexy android_plugin/
## README.md lines 225 to 241).

## [{name, attrs: Dictionary, path: String ("manifest/application/meta-data")}]
## or an empty array when the text is not XML.
static func elements(text: String) -> Array:
	var out: Array = []
	if text.strip_edges() == "":
		return out
	var parser := XMLParser.new()
	# A UTF-8 byte order mark is not XML; Godot's own template file carries one.
	var clean := text
	if clean.begins_with("﻿"):
		clean = clean.substr(1)
	if parser.open_buffer(clean.to_utf8_buffer()) != OK:
		return out
	var stack: PackedStringArray = PackedStringArray()
	while parser.read() == OK:
		var kind := parser.get_node_type()
		if kind == XMLParser.NODE_ELEMENT:
			var name := parser.get_node_name()
			var attrs: Dictionary = {}
			for i in parser.get_attribute_count():
				attrs[parser.get_attribute_name(i)] = parser.get_attribute_value(i)
			var path := "/".join(stack + PackedStringArray([name]))
			out.append({"name": name, "attrs": attrs, "path": path})
			if not parser.is_empty():
				stack.append(name)
		elif kind == XMLParser.NODE_ELEMENT_END:
			if not stack.is_empty():
				stack.remove_at(stack.size() - 1)
	return out


## Elements whose path ends with `tail` ("uses-permission",
## "application/activity", ...).
static func find(els: Array, tail: String) -> Array:
	var out: Array = []
	for e in els:
		var p := String((e as Dictionary)["path"])
		if p == tail or p.ends_with("/" + tail):
			out.append(e)
	return out


## The permission names a manifest asks for, each with its attributes:
## {name: [attrs, attrs...]} (a list, so a second declaration is visible).
## Counts <uses-permission> and <uses-permission-sdk-23> alike.
static func permissions(els: Array) -> Dictionary:
	var out: Dictionary = {}
	for e in els:
		var d: Dictionary = e
		if String(d["path"]) != "manifest/uses-permission" and String(d["path"]) != "manifest/uses-permission-sdk-23":
			continue
		var attrs: Dictionary = d["attrs"]
		var name := String(attrs.get("android:name", ""))
		if not out.has(name):
			out[name] = []
		var copy := attrs.duplicate()
		copy["__element"] = String(d["name"])
		(out[name] as Array).append(copy)
	return out


## <uses-permission> lines inside a GDScript export plugin's
## _get_android_manifest_element_contents, or a plain manifest fragment:
## {name: [attrs...]}. The fragment is wrapped so the XML reader sees one root.
static func fragment_permissions(fragment: String) -> Dictionary:
	var els := elements("<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\">%s</manifest>" % fragment)
	return permissions(els)
