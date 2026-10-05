#!/usr/bin/env python3
"""PREFLIGHT -- is every staged plugin AAR younger than the source it was built from?

Port of the first prototype's tools/preflight_aars.py (D:/GitHub/ix64-hexy),
for the port's three plugins (build-order step B2, slice 2).

THE DEFECT. `addons/<mod>/bin/{debug,release}/*.aar` is git-ignored build
output. A forgotten rebuild ships an OLD plugin under a NEW script and the
failure is silent: the APK builds, installs, runs, and answers the previous
question. So this check runs before every export (tools/android/export_apk.sh)
and a nonzero exit stops it.

It compares, per module, the newest mtime of the module's source (its src/
tree: Kotlin, C++, CMakeLists, manifest; its build.gradle.kts; and the shared
build files every module is built with: the root settings and build scripts and
buildSrc) with each staged AAR, and refuses when the source is newer or an AAR
is missing. The AAR checked is the exact file the export plugin loads: the
path addons/<mod>/export_plugin.gd returns from _get_android_libraries for
that flavour, never "some .aar in the folder" (a newer unrelated AAR beside a
stale shipped one must not pass). It also holds addons/<mod>/bin/VERSION to the Kotlin's
PLUGIN_VERSION, the other half of the handshake scripts/logic/voice/seam.gd
runs on the phone. It builds nothing: the fix is
`bash tools/android/build_plugins.sh`.

    python tools/preflight_aars.py              # the plugins project.godot turns on
    python tools/preflight_aars.py --all        # all three modules
    python tools/preflight_aars.py ixmnn        # one module
    python tools/preflight_aars.py --root DIR   # another project tree (tests)

Exit 0 = every checked AAR is at least as new as its source.
"""

from __future__ import annotations

import datetime as _dt
import os
import re
import sys

# Closed on purpose: the same list android_plugin/settings.gradle.kts includes.
MODULES = ["ixmnn", "ixmesh", "ixloc", "ixvoice", "ixbody"]
FLAVOURS = ["debug", "release"]
VERSION_RE = re.compile(r'PLUGIN_VERSION\s*=\s*"([^"]+)"')
ENABLED_RE = re.compile(r'res://addons/([A-Za-z0-9_]+)/plugin\.cfg')
# Build output a module may hold inside its own folder; never source.
SKIP_DIRS = {"build", ".cxx", ".gradle", ".kotlin", "assets"}
# Shared build files: a change here changes every AAR.
SHARED = ["settings.gradle.kts", "build.gradle.kts", "gradle.properties",
          os.path.join("buildSrc", "build.gradle.kts"),
          os.path.join("buildSrc", "src")]


def _stamp(ts: float) -> str:
    return _dt.datetime.fromtimestamp(ts).strftime("%Y-%m-%d %H:%M:%S")


def _newest_under(path: str) -> tuple[float, str]:
    if os.path.isfile(path):
        return os.path.getmtime(path), path
    best, best_path = 0.0, ""
    for dirpath, dirnames, filenames in os.walk(path):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            p = os.path.join(dirpath, name)
            try:
                ts = os.path.getmtime(p)
            except OSError:
                continue
            if ts > best:
                best, best_path = ts, p
    return best, best_path


def newest_source(root: str, mod: str) -> tuple[float, str]:
    """(mtime, path) of the most recently touched source the module's AAR is built from."""
    plugins = os.path.join(root, "android_plugin")
    best, best_path = _newest_under(os.path.join(plugins, mod, "src"))
    if best == 0.0:
        return 0.0, ""
    extras = [os.path.join(plugins, mod, "build.gradle.kts")]
    extras += [os.path.join(plugins, s) for s in SHARED]
    for extra in extras:
        if os.path.exists(extra):
            ts, p = _newest_under(extra)
            if ts > best:
                best, best_path = ts, p
    return best, best_path


def loaded_aars(root: str, mod: str) -> dict[str, str]:
    """{flavour: path} of the AAR addons/<mod>/export_plugin.gd hands the export.

    The paths are the string literals in _get_android_libraries, relative to
    addons/ as Godot reads them; the flavour is the bin/<flavour>/ folder the
    literal names. A flavour the export plugin does not name is absent.
    """
    path = os.path.join(root, "addons", mod, "export_plugin.gd")
    if not os.path.exists(path):
        return {}
    with open(path, encoding="utf-8") as fh:
        text = fh.read()
    m = re.search(r"func\s+_get_android_libraries\b.*?(?=\n\s*func\s|\Z)", text, re.S)
    if not m:
        return {}
    out: dict[str, str] = {}
    for lit in re.findall(r'"([^"]+\.aar)"', m.group(0)):
        parts = lit.replace("\\", "/").split("/")
        if len(parts) >= 3 and parts[0] == mod and parts[1] == "bin" and parts[2] in FLAVOURS:
            out.setdefault(parts[2], os.path.join(root, "addons", *parts))
    return out


def staged(root: str, mod: str) -> list[tuple[str, float, str]]:
    """[(flavour, mtime, path)] for the exact AAR the export plugin loads per
    flavour; mtime -1 when that file is missing, path "" when the export
    plugin names none."""
    want = loaded_aars(root, mod)
    out = []
    for flavour in FLAVOURS:
        found = want.get(flavour, "")
        ts = os.path.getmtime(found) if found and os.path.isfile(found) else -1.0
        out.append((flavour, ts, found))
    return out


def declared_version(root: str, mod: str) -> str:
    src = os.path.join(root, "android_plugin", mod, "src", "main", "kotlin")
    for dirpath, _dirnames, filenames in os.walk(src):
        for name in sorted(filenames):
            if not name.endswith(".kt"):
                continue
            with open(os.path.join(dirpath, name), encoding="utf-8") as fh:
                m = VERSION_RE.search(fh.read())
                if m:
                    return m.group(1)
    return ""


def enabled_modules(root: str) -> list[str]:
    """The plugin modules project.godot turns on ([editor_plugins] enabled)."""
    path = os.path.join(root, "project.godot")
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as fh:
        text = fh.read()
    on = []
    in_section = False
    for line in text.splitlines():
        s = line.strip()
        if s.startswith("["):
            in_section = s == "[editor_plugins]"
            continue
        if in_section and s.startswith("enabled="):
            on += ENABLED_RE.findall(s)
    return [m for m in MODULES if m in on]


def check(root: str, mod: str) -> list[str]:
    """The complaints about one module. Empty means it is fit to export."""
    bad: list[str] = []
    src_ts, src_path = newest_source(root, mod)
    if src_ts == 0.0:
        return ["%s: no source under android_plugin/%s/src/" % (mod, mod)]
    for flavour, aar_ts, aar_path in staged(root, mod):
        if not aar_path:
            bad.append("%s/%s: addons/%s/export_plugin.gd names no %s AAR in _get_android_libraries"
                       % (mod, flavour, mod, flavour))
            continue
        if aar_ts < 0:
            bad.append("%s/%s: NO AAR STAGED -- %s, the file the export plugin loads, is missing"
                       % (mod, flavour, os.path.relpath(aar_path, root)))
            continue
        if aar_ts < src_ts:
            bad.append("%s/%s: STALE -- source %s (%s) is newer than %s (%s)"
                       % (mod, flavour, os.path.relpath(src_path, root), _stamp(src_ts),
                          os.path.relpath(aar_path, root), _stamp(aar_ts)))
    want = declared_version(root, mod)
    stamp_path = os.path.join(root, "addons", mod, "bin", "VERSION")
    if not want:
        bad.append("%s: no PLUGIN_VERSION constant in its Kotlin" % mod)
    elif not os.path.exists(stamp_path):
        bad.append("%s: no addons/%s/bin/VERSION -- never staged" % (mod, mod))
    else:
        with open(stamp_path, encoding="utf-8") as fh:
            got = fh.read().strip()
        if got != want:
            bad.append("%s: staged stamp %s but the source says %s" % (mod, got or "(empty)", want))
    return bad


def main(argv: list[str]) -> int:
    args = argv[1:]
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if "--root" in args:
        i = args.index("--root")
        if i + 1 >= len(args):
            print("--root needs a folder", file=sys.stderr)
            return 2
        root = os.path.abspath(args[i + 1])
        del args[i:i + 2]
    every = "--all" in args
    args = [a for a in args if a != "--all"]
    unknown = [m for m in args if m not in MODULES]
    if unknown:
        print("unknown module(s): %s" % ", ".join(unknown), file=sys.stderr)
        return 2
    mods = args or (MODULES if every else enabled_modules(root))
    if not mods:
        print("preflight: project.godot turns on no plugin module; nothing to check.")
        return 0

    complaints: list[str] = []
    for mod in mods:
        bad = check(root, mod)
        complaints += bad
        print("%-8s %s" % (mod, "ok" if not bad else "STALE"))
    if not complaints:
        print("\npreflight: every checked aar is at least as new as its source.")
        return 0
    print("", file=sys.stderr)
    for line in complaints:
        print("preflight: " + line, file=sys.stderr)
    print("\npreflight: run `bash tools/android/build_plugins.sh` before exporting.", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
