# Local test gate (no CI)
Install once per clone: `tools/install_gate.ps1 -Godot <godot-console.exe>` (or `tools/install_gate.sh <godot>`).
It sets `core.hooksPath=tools/hooks` and `hexy.godot`, then runs the gate once.
Manual run: `tools/gate.sh` (uses `$GODOT`, else `git config hexy.godot`).

What blocks:
- `pre-push`: runs the gate on each pushed commit; red blocks the push.
- `pre-merge-commit`: runs the gate on the merge result; red blocks merges into `port/skeleton` or `main` only.

Ledger: `build/gate/ledger.txt`, one line per run: `<utc time> <sha> TOTAL n/n files passed, x/x checks -- PASS|FAIL`.
Full output per run: `build/gate/<sha>.log`. Tests run with APPDATA redirected to a temp dir.

Bypass (loud, recorded as `SKIPPED` in the ledger): `HEXY_GATE=skip git push`.

Brain pack exporter (build computer only, Python): tools/flywire/README.md.
