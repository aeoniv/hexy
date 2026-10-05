#!/usr/bin/env python3
"""THE APK'S OWN MANIFEST, AS XML (build-order step B2, slice 2).

The permission test (tests/android/test_android_manifest.gd) must read the
manifest the phone will read: the binary AndroidManifest.xml packaged inside
the APK, not a Gradle intermediate beside it. A permission added at packaging
(a library's manifest, a late merge, a plugin's fragment) is then in what the
test reads, so it cannot escape the gate.

This tool asks aapt2 (`aapt2 dump xmltree --file AndroidManifest.xml APK`)
for the packaged manifest and writes it back as plain XML with the android:
prefix, decoding the integer attributes the test reads by name (launchMode,
configChanges, protectionLevel, usesPermissionFlags, foregroundServiceType).

    python tools/android/apk_manifest.py APK [--out FILE]
    python tools/android/apk_manifest.py --from-xmltree DUMP [--out FILE]

aapt2 is found under $ANDROID_HOME (or $ANDROID_SDK_ROOT, or the default SDK
folder of the user) in the newest build-tools. Exit 0 = the XML was written
(stdout, or FILE); 2 = no aapt2 or no APK; 1 = aapt2 or the parse failed.
"""

from __future__ import annotations

import glob
import os
import re
import subprocess
import sys
from xml.sax.saxutils import escape, quoteattr

ANDROID_NS = "http://schemas.android.com/apk/res/android"

LAUNCH_MODES = {0: "standard", 1: "singleTop", 2: "singleTask", 3: "singleInstance",
                4: "singleInstancePerTask"}
CONFIG_CHANGES = [(0x0001, "mcc"), (0x0002, "mnc"), (0x0004, "locale"), (0x0008, "touchscreen"),
                  (0x0010, "keyboard"), (0x0020, "keyboardHidden"), (0x0040, "navigation"),
                  (0x0080, "orientation"), (0x0100, "screenLayout"), (0x0200, "uiMode"),
                  (0x0400, "screenSize"), (0x0800, "smallestScreenSize"), (0x1000, "density"),
                  (0x2000, "layoutDirection"), (0x4000, "colorMode"), (0x8000, "grammaticalGender"),
                  (0x10000000, "fontWeightAdjustment"), (0x40000000, "fontScale")]
PROTECTION_BASE = {0: "normal", 1: "dangerous", 2: "signature", 3: "signatureOrSystem", 4: "internal"}
PROTECTION_FLAGS = [(0x10, "privileged"), (0x20, "development"), (0x40, "appop"), (0x80, "pre23"),
                    (0x100, "installer"), (0x200, "verifier"), (0x400, "preinstalled"), (0x800, "setup"),
                    (0x1000, "instant"), (0x2000, "runtime"), (0x4000, "oem"),
                    (0x8000, "vendorPrivileged"), (0x10000, "textClassifier")]
PERMISSION_FLAGS = [(0x10000, "neverForLocation")]
FGS_TYPES = [(0x1, "dataSync"), (0x2, "mediaPlayback"), (0x4, "phoneCall"), (0x8, "location"),
             (0x10, "connectedDevice"), (0x20, "mediaProjection"), (0x40, "camera"),
             (0x80, "microphone"), (0x100, "health"), (0x200, "remoteMessaging"),
             (0x400, "systemExempted"), (0x800, "shortService"), (0x2000, "mediaProcessing"),
             (0x40000000, "specialUse")]

LINE_RE = re.compile(r"^(\s*)([NEA]): (.*)$")
ELEMENT_RE = re.compile(r"^(\S+) \(line=\d+\)$")
ATTR_RE = re.compile(r"^(.+?)(?:\(0x[0-9a-fA-F]+\))?=(.*)$")
QUOTED_RE = re.compile(r'^"((?:[^"\\]|\\.)*)"')


def _flags(value: int, table: list[tuple[int, str]]) -> str:
    names, left = [], value
    for bit, name in table:
        if value & bit:
            names.append(name)
            left &= ~bit
    if left:
        names.append("0x%x" % left)
    return "|".join(names) if names else "0"


def _decode(name: str, raw: str) -> str:
    """The value of one attribute as a manifest author would write it."""
    m = QUOTED_RE.match(raw)
    if m:
        return re.sub(r"\\(.)", r"\1", m.group(1))
    value = re.sub(r"^\(type 0x[0-9a-fA-F]+\)", "", raw.strip())
    try:
        num = int(value, 16) if value.lower().startswith("0x") else int(value)
    except ValueError:
        return value
    if name == "android:launchMode":
        return LAUNCH_MODES.get(num, str(num))
    if name == "android:configChanges":
        return _flags(num, CONFIG_CHANGES)
    if name == "android:protectionLevel":
        base = PROTECTION_BASE.get(num & 0xF, "0x%x" % (num & 0xF))
        rest = num & ~0xF
        return base if not rest else base + "|" + _flags(rest, PROTECTION_FLAGS)
    if name == "android:usesPermissionFlags":
        return _flags(num, PERMISSION_FLAGS)
    if name == "android:foregroundServiceType":
        return _flags(num, FGS_TYPES)
    if name == "android:maxSdkVersion":
        return str(num)  # (b6w) the API level as written, whether dumped as 30 or 0x1e
    return value


def _attr_name(name: str) -> str:
    if name.startswith(ANDROID_NS + ":"):
        return "android:" + name[len(ANDROID_NS) + 1:]
    if name.startswith("http"):
        # Another namespace: keep its local name, marked so it is visible.
        return "ns:" + name.rsplit(":", 1)[-1]
    return name


def xmltree_to_xml(dump: str) -> str:
    """aapt2's `dump xmltree` text, as an XML document."""
    root = None
    stack: list[tuple[int, dict]] = []
    for line in dump.splitlines():
        m = LINE_RE.match(line)
        if not m:
            continue
        indent, kind, rest = len(m.group(1)), m.group(2), m.group(3)
        if kind == "N":
            continue
        while stack and stack[-1][0] >= indent:
            stack.pop()
        if kind == "E":
            em = ELEMENT_RE.match(rest)
            if not em:
                raise ValueError("unreadable element line: %r" % line)
            el = {"name": em.group(1), "attrs": [], "children": []}
            if stack:
                stack[-1][1]["children"].append(el)
            elif root is None:
                root = el
            else:
                raise ValueError("a second root element: %r" % line)
            stack.append((indent, el))
        else:
            am = ATTR_RE.match(rest)
            if not am or not stack:
                raise ValueError("unreadable attribute line: %r" % line)
            name = _attr_name(am.group(1))
            stack[-1][1]["attrs"].append((name, _decode(name, am.group(2))))
    if root is None or root["name"] != "manifest":
        raise ValueError("no <manifest> root in the dump")
    out = ['<?xml version="1.0" encoding="utf-8"?>']

    def emit(el: dict, depth: int, is_root: bool) -> None:
        pad = "\t" * depth
        attrs = ""
        if is_root:
            attrs += ' xmlns:android="%s"' % ANDROID_NS
        for k, v in el["attrs"]:
            attrs += " %s=%s" % (k, quoteattr(v))
        if el["children"]:
            out.append("%s<%s%s>" % (pad, el["name"], attrs))
            for c in el["children"]:
                emit(c, depth + 1, False)
            out.append("%s</%s>" % (pad, escape(el["name"])))
        else:
            out.append("%s<%s%s />" % (pad, el["name"], attrs))

    emit(root, 0, True)
    return "\n".join(out) + "\n"


def find_aapt2() -> str:
    homes = [os.environ.get("ANDROID_HOME", ""), os.environ.get("ANDROID_SDK_ROOT", "")]
    profile = os.environ.get("USERPROFILE") or os.path.expanduser("~")
    homes.append(os.path.join(profile, "AppData", "Local", "Android", "Sdk"))
    for home in homes:
        if not home:
            continue
        found = glob.glob(os.path.join(home, "build-tools", "*", "aapt2.exe")) + \
            glob.glob(os.path.join(home, "build-tools", "*", "aapt2"))

        def key(p: str) -> list[int]:
            ver = os.path.basename(os.path.dirname(p))
            return [int(x) if x.isdigit() else 0 for x in re.split(r"[.\-]", ver)]

        if found:
            return sorted(found, key=key)[-1]
    return ""


def main(argv: list[str]) -> int:
    args = argv[1:]
    out_path = ""
    if "--out" in args:
        i = args.index("--out")
        if i + 1 >= len(args):
            print("--out needs a file", file=sys.stderr)
            return 2
        out_path = args[i + 1]
        del args[i:i + 2]
    if len(args) == 2 and args[0] == "--from-xmltree":
        with open(args[1], encoding="utf-8") as fh:
            dump = fh.read()
    elif len(args) == 1:
        apk = args[0]
        if not os.path.isfile(apk):
            print("apk_manifest: no APK at %s" % apk, file=sys.stderr)
            return 2
        aapt2 = find_aapt2()
        if not aapt2:
            print("apk_manifest: no aapt2 under ANDROID_HOME/build-tools", file=sys.stderr)
            return 2
        proc = subprocess.run([aapt2, "dump", "xmltree", "--file", "AndroidManifest.xml", apk],
                              capture_output=True, text=True, encoding="utf-8", errors="replace")
        if proc.returncode != 0:
            print("apk_manifest: aapt2 failed (%d): %s" % (proc.returncode, proc.stderr.strip()),
                  file=sys.stderr)
            return 1
        dump = proc.stdout
    else:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        xml = xmltree_to_xml(dump)
    except ValueError as exc:
        print("apk_manifest: %s" % exc, file=sys.stderr)
        return 1
    if out_path:
        with open(out_path, "w", encoding="utf-8", newline="\n") as fh:
            fh.write(xml)
    else:
        sys.stdout.write(xml)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
