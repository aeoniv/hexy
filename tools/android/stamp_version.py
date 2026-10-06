#!/usr/bin/env python3
"""THE VERSION NAMES THE COMMIT -- build-order step B2, slice 2.

A version that is never bumped lies: project.godot said 0.0.0 for every build,
and in the first prototype an install printed Success and installed nothing,
twice in one day (ix64-hexy docs/FIELD.md lines 121 to 137), with nothing on
the phone to tell the builds apart. So every export is stamped with the commit
it was built from, and the installed app's version is read back over adb
(tools/android/install_apk.sh). No row on 08 shows it (the prototype draws none).

  versionName = <application/config/version>+<12-hex sha>[.dirty]
                (project.godot config/version, which export_presets.cfg's empty
                version/name falls back to, carries the stamp)
  versionCode = the number of commits behind HEAD, so a later commit on the
                same line always installs over an earlier one

The two tracked files are stamped only for the length of an export and put back
byte for byte (`restore`); a stamped tree is never committed.

    python tools/android/stamp_version.py describe            # prints name and code
    python tools/android/stamp_version.py apply   [--root R] [--sha S --count N --dirty 0|1]
    python tools/android/stamp_version.py restore [--root R]
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys

BACKUP_DIR = os.path.join("build", "android", "stamp-backup")
FILES = ["project.godot", "export_presets.cfg"]
VERSION_RE = re.compile(r'^config/version="([^"]*)"\s*$', re.M)
CODE_RE = re.compile(r'^version/code=\d+\s*$', re.M)
NAME_RE = re.compile(r'^version/name="([^"]*)"\s*$', re.M)


def _git(root: str, *args: str) -> str:
    return subprocess.run(["git", "-C", root, *args], check=True, capture_output=True,
                          text=True).stdout.strip()


def head(root: str) -> tuple[str, int, bool]:
    sha = _git(root, "rev-parse", "--short=12", "HEAD")
    count = int(_git(root, "rev-list", "--count", "HEAD"))
    dirty = _git(root, "status", "--porcelain", "--untracked-files=no") != ""
    return sha, count, dirty


def base_version(project_text: str) -> str:
    m = VERSION_RE.search(project_text)
    if not m:
        raise ValueError("project.godot has no application config/version line")
    return m.group(1).split("+", 1)[0]


def stamped_name(base: str, sha: str, dirty: bool) -> str:
    return "%s+%s%s" % (base, sha, ".dirty" if dirty else "")


def apply(root: str, sha: str, count: int, dirty: bool) -> tuple[str, int]:
    backup = os.path.join(root, BACKUP_DIR)
    if os.path.isdir(backup) and os.listdir(backup):
        raise RuntimeError("a stamp is already applied (%s holds the originals): run restore first" % backup)
    os.makedirs(backup, exist_ok=True)
    for name in FILES:
        shutil.copy2(os.path.join(root, name), os.path.join(backup, name))
    pg = os.path.join(root, "project.godot")
    with open(pg, encoding="utf-8", newline="") as fh:
        text = fh.read()
    name = stamped_name(base_version(text), sha, dirty)
    text = VERSION_RE.sub('config/version="%s"' % name, text, count=1)
    with open(pg, "w", encoding="utf-8", newline="") as fh:
        fh.write(text)
    ep = os.path.join(root, "export_presets.cfg")
    with open(ep, encoding="utf-8", newline="") as fh:
        text = fh.read()
    if not CODE_RE.search(text):
        raise ValueError("export_presets.cfg has no version/code line")
    for m in NAME_RE.finditer(text):
        if m.group(1) != "":
            raise ValueError("export_presets.cfg version/name must stay empty so it falls back to "
                             "project.godot config/version (it reads %r)" % m.group(1))
    text = CODE_RE.sub("version/code=%d" % count, text)
    with open(ep, "w", encoding="utf-8", newline="") as fh:
        fh.write(text)
    return name, count


def restore(root: str) -> bool:
    backup = os.path.join(root, BACKUP_DIR)
    if not os.path.isdir(backup):
        return False
    restored = False
    for name in FILES:
        src = os.path.join(backup, name)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(root, name))
            os.remove(src)
            restored = True
    return restored


def main(argv: list[str]) -> int:
    args = argv[1:]
    if not args:
        print(__doc__)
        return 2
    cmd = args.pop(0)
    opts = {}
    while args:
        key = args.pop(0)
        if not key.startswith("--") or not args:
            print("bad argument %s" % key, file=sys.stderr)
            return 2
        opts[key[2:]] = args.pop(0)
    root = os.path.abspath(opts.get("root", os.path.dirname(os.path.dirname(
        os.path.dirname(os.path.abspath(__file__))))))
    if cmd == "restore":
        print("stamp_version: restored" if restore(root) else "stamp_version: nothing to restore")
        return 0
    if "sha" in opts:
        sha, count, dirty = opts["sha"], int(opts.get("count", "1")), opts.get("dirty", "0") == "1"
    else:
        sha, count, dirty = head(root)
    if cmd == "describe":
        with open(os.path.join(root, "project.godot"), encoding="utf-8") as fh:
            print("%s %d" % (stamped_name(base_version(fh.read()), sha, dirty), count))
        return 0
    if cmd == "apply":
        name, code = apply(root, sha, count, dirty)
        print("%s %d" % (name, code))
        return 0
    print("unknown command %s" % cmd, file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
