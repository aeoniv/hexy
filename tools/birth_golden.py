"""Make the golden tables for steps B17 (birth figure) and B18 (match) from
ix64-core's own engines. Run ONCE on the build computer; the JSON ships with
the tests. ix64-core is only read: no file is written there (bytecode off).

  natal  -- with the Python that has pyswisseph (huohoutu's engine):
      python tools/birth_golden.py natal  > tests/golden/birth_figure_golden.json
  match  -- with apps/humandesign's own venv (geopy, timezonefinder, pytz):
      D:/GitHub/ix64-core/apps/humandesign/.venv/Scripts/python.exe \
          tools/birth_golden.py match > tests/golden/birth_match_golden.json

Every number in the output is what the ix64-core function named next to it
returned; this script only picks the instants and writes the answers down.
"""
from __future__ import annotations

import json
import random
import subprocess
import sys
from datetime import datetime, timedelta, timezone

sys.dont_write_bytecode = True

IX64 = "D:/GitHub/ix64-core"
LINE = 0.9375
UNIX0 = datetime(1970, 1, 1, tzinfo=timezone.utc)
SPAN_FROM = datetime(1950, 1, 1, tzinfo=timezone.utc)
SPAN_TO = datetime(2051, 1, 1, tzinfo=timezone.utc)  # 1950 .. 2050 inclusive


def _ix64_sha() -> str:
    try:
        return subprocess.run(["git", "-C", IX64, "rev-parse", "HEAD"], capture_output=True,
                              text=True, check=True).stdout.strip()
    except Exception:  # pragma: no cover - provenance only
        return "unknown"


def _unix(dt: datetime) -> int:
    return int((dt - UNIX0).total_seconds())


def _edge(longitude: float, anchor: float) -> float:
    """Distance in degrees from `longitude` to the nearest line edge of the wheel."""
    x = ((longitude - anchor) % 360.0) % LINE
    return min(x, LINE - x)


def _random_instants(seed: int, n: int) -> list[datetime]:
    """n instants to the minute, uniform over 1950-01-01 .. 2050-12-31 UTC."""
    rng = random.Random(seed)
    minutes = int((SPAN_TO - SPAN_FROM).total_seconds() // 60)
    return [SPAN_FROM + timedelta(minutes=rng.randrange(minutes)) for _ in range(n)]


# ── B17: huohoutu natal.py (compute_chart, the Sun and the Earth) ────────────

def natal_table() -> dict:
    sys.path.insert(0, f"{IX64}/apps/huohoutu/engine")
    import swisseph as swe
    from huohoutu import natal

    anchor = natal.rave_anchor_longitude()

    def row(at: datetime, why: str) -> dict:
        c = natal.compute_chart(at)  # tz-aware UTC instant; the default design: 88 deg arc
        p, d = c.personality, c.design
        return {
            "why": why,
            "utc": at.isoformat(),
            "unix": _unix(at),
            "jd": c.birth_jd,
            "sun_lon": p["Sun"].longitude,
            "sun": [p["Sun"].hexagram_id, p["Sun"].line],
            "earth": [p["Earth"].hexagram_id, p["Earth"].line],
            "sun_edge": _edge(p["Sun"].longitude, anchor),
            "design_jd": c.design_jd,
            "design_days": c.design_days_before_birth,
            "design_sun_lon": d["Sun"].longitude,
            "design_sun": [d["Sun"].hexagram_id, d["Sun"].line],
            "design_earth": [d["Earth"].hexagram_id, d["Earth"].line],
            "design_sun_edge": _edge(d["Sun"].longitude, anchor),
        }

    rows = []
    # From engine/tests/test_natal.py: the known-good chart (1988-07-04 14:30
    # America/Sao_Paulo = 17:30 UTC) and the season instants of the arc tests.
    rows.append(row(datetime(1988, 7, 4, 17, 30, tzinfo=timezone.utc), "test_natal.py KNOWN_GOOD_BIRTH"))
    for m, dd in ((1, 3), (3, 21), (7, 4), (10, 10)):
        rows.append(row(datetime(1990, m, dd, 12, 0, tzinfo=timezone.utc), "test_natal.py season instant"))
    # SPEC.md 13.2: the Rave New Year instant the anchor is derived from.
    rows.append(row(natal.RAVE_NEW_YEAR_UTC, "natal.py RAVE_NEW_YEAR_UTC"))
    # B17 gate "bit order": the first noon from 2000-01-01 on whose Sun natal.py
    # puts in Gate 24 more than 0.1 deg from a line edge (2000's all lie nearer).
    day = datetime(2000, 1, 1, 12, 0, tzinfo=timezone.utc)
    while True:
        a = natal.compute_chart(day).personality["Sun"]
        if a.hexagram_id == 24 and _edge(a.longitude, anchor) > 0.1:
            rows.append(row(day, "first noon from 2000-01-01 with the Sun in Gate 24, 0.1 deg clear of a line edge (natal.py)"))
            break
        day += timedelta(days=1)
    for at in _random_instants(1717, 400):
        rows.append(row(at, "random minute 1950-2050, seed 1717"))

    return {
        "source": {
            "made_by": "tools/birth_golden.py natal",
            "engine": "ix64-core apps/huohoutu/engine/huohoutu/natal.py compute_chart (Sun, Earth; design = 88 deg solar arc)",
            "ix64_core_commit": _ix64_sha(),
            "pyswisseph": swe.version,
            "ephemeris": "pyswisseph built-in Moshier (no data files), as test_natal.py records",
            "anchor": anchor,
            "made": datetime.now(timezone.utc).date().isoformat(),
        },
        "rows": rows,
    }


# ── B18: humandesign_app.py (the real chart and the real compatibility) ─────

def match_table() -> dict:
    sys.path.insert(0, f"{IX64}/apps/humandesign/humandesign")
    from humandesign_app import HumanDesign

    kb = HumanDesign.knowledge_base
    aspects = kb["planets_aspects"]
    ours = ["Sun_Birth", "Earth_Birth", "Sun_Design", "Earth_Design"]

    # The rule alone: every pair of lines through calculate_lines_compatibility,
    # on bare instances that hold one Sun line per side (the real method reads
    # activated_body['gates'][side]); every pair of the twelve profiles through
    # get_profile_compatibility, as apps/humandesign/tests/test_profile.py does.
    def bare(line_p: int, line_d: int):
        hd = HumanDesign.__new__(HumanDesign)
        hd.activated_body = {"gates": {
            "personality": {"planet": ["Sun"], "hexagram": [1], "line": [line_p]},
            "design": {"planet": ["Sun"], "hexagram": [1], "line": [line_d]},
        }}
        return hd

    lines_rule = []
    for a in range(1, 7):
        for b in range(1, 7):
            got = HumanDesign.calculate_lines_compatibility(bare(a, a), bare(b, b))
            lines_rule.append([a, b, got[aspects["Sun_Birth"]]])

    class Fake:
        def __init__(self, profile: str):
            self.activated_body = {"profile_str": profile}
            self.knowledge_base = kb

    profiles = sorted(["1/3", "1/4", "2/4", "2/5", "3/5", "3/6", "4/1", "4/6", "5/1", "5/2", "6/2", "6/3"])
    profile_rule = [[a, b, HumanDesign.get_profile_compatibility(Fake(a), Fake(b))]
                    for a in profiles for b in profiles]

    # Real charts: births at latitude 0, longitude 0, whose zone timezonefinder
    # gives as Etc/GMT, so the local time typed is the UTC instant.
    births = []
    charts = []
    for at in _random_instants(1818, 24):
        hd = HumanDesign(at.strftime("%Y/%m/%d %H:%M"), latitude=0.0, longitude=0.0)
        assert hd.birth_date_time == at, (hd.birth_date_time, at)
        g = hd.activated_body["gates"]
        def hl(planet: str, side: str) -> list:
            i = g[side]["planet"].index(planet)
            return [g[side]["hexagram"][i], g[side]["line"][i]]
        births.append({
            "utc": at.isoformat(),
            "unix": _unix(at),
            "profile": hd.activated_body.get("profile_str"),
            "sun": hl("Sun", "personality"), "earth": hl("Earth", "personality"),
            "design_sun": hl("Sun", "design"), "design_earth": hl("Earth", "design"),
            "sun_lon": hd.birth_positions["Sun"] % 360.0,
            "design_sun_lon": hd.design_positions["Sun"] % 360.0,
            "sun_edge": _edge(hd.birth_positions["Sun"], HumanDesign.get_start_position()),
            "design_sun_edge": _edge(hd.design_positions["Sun"], HumanDesign.get_start_position()),
        })
        charts.append(hd)

    def pair(i: int, j: int) -> dict:
        h1, h2 = charts[i], charts[j]
        raw = HumanDesign.calculate_lines_compatibility(h1, h2)
        lines = {}
        for key in ours:
            name = aspects[key]
            a1 = HumanDesign.hex_line_for_aspect(h1, key)
            a2 = HumanDesign.hex_line_for_aspect(h2, key)
            lines[name] = {"compatibility": raw[name], "profile1_hexagram": a1[0], "profile2_hexagram": a2[0],
                           "profile1_line": a1[1], "profile2_line": a2[1]}
        return {
            "a": i, "b": j,
            "profile1": h1.activated_body.get("profile_str"),
            "profile2": h2.activated_body.get("profile_str"),
            "profile_compatibility": HumanDesign.get_profile_compatibility(h1, h2),
            "lines_compatibility": lines,
        }

    # Every unordered pair once; a fifth of them again the other way round (the
    # swap, as ix64-core itself answers it); and some people with themselves.
    n = len(charts)
    pairs = [pair(i, j) for i in range(n) for j in range(i + 1, n)]
    pairs += [pair(j, i) for i in range(n) for j in range(i + 1, n) if (i + j) % 5 == 0]
    pairs += [pair(i, i) for i in range(0, n, 5)]

    return {
        "source": {
            "made_by": "tools/birth_golden.py match",
            "engine": "ix64-core apps/humandesign/humandesign/humandesign_app.py: HumanDesign(...), "
                      "calculate_lines_compatibility, get_profile_compatibility, hex_line_for_aspect",
            "ix64_core_commit": _ix64_sha(),
            "anchor": HumanDesign.get_start_position(),
            "zone_at_0_0": "Etc/GMT (timezonefinder)",
            "made": datetime.now(timezone.utc).date().isoformat(),
        },
        "planets_aspects": list(aspects.items()),
        "lines_rule": lines_rule,
        "profile_rule": profile_rule,
        "births": births,
        "pairs": pairs,
    }


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else ""
    if what == "natal":
        out = natal_table()
    elif what == "match":
        out = match_table()
    else:
        sys.exit("usage: birth_golden.py natal|match")
    # One object per line for the long lists, so a diff names the row that moved.
    parts = []
    for k, v in out.items():
        if isinstance(v, list):
            body = ",\n".join("  " + json.dumps(x, ensure_ascii=False) for x in v)
            parts.append(f' {json.dumps(k)}: [\n{body}\n ]')
        else:
            parts.append(f' {json.dumps(k)}: {json.dumps(v, ensure_ascii=False, indent=1)}')
    sys.stdout.write("{\n" + ",\n".join(parts) + "\n}\n")
