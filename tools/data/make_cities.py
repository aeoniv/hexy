"""Builds packs/hexy-cities-v1/cities.json, the offline city index of the birth ask.

Run:  python -I tools/data/make_cities.py [cities.json] [cityMap.json] [out.json]

Inputs (both read-only, from the ix64-core checkout):
  cities.json  apps/hexmana/src/data/cities.json  GeoNames cities15000, CC BY 4.0
               (countries, regions, cities [name, ascii, countryIdx, regionIdx, lat, lon],
               in population order)
  cityMap.json node_modules/.pnpm/city-timezones@1.3.4/node_modules/city-timezones/data/cityMap.json
               (MIT; lat, lng, timezone, country per city)

Every city gets an IANA time zone: the nearest cityMap entry (great circle) in
the same country, else the nearest entry anywhere. Output rows keep the input
order (population) and add the zone index at the end:
  [name, ascii, countryIdx, regionIdx, lat, lon, zoneIdx]
Stdlib only; same input gives the same bytes out.
"""
import json
import math
from pathlib import Path
import sys

HERE_ROOT = "D:/GitHub/ix64-core/"
SRC_CITIES = HERE_ROOT + "apps/hexmana/src/data/cities.json"
SRC_ZONES = HERE_ROOT + "node_modules/.pnpm/city-timezones@1.3.4/node_modules/city-timezones/data/cityMap.json"
OUT = "packs/hexy-cities-v1/cities.json"

SOURCE = ("GeoNames cities15000, CC BY 4.0, https://download.geonames.org ; "
          "time zones by nearest entry of city-timezones 1.3.4 (MIT)")

# GeoNames country name -> the name cityMap uses for the same country.
ALIAS = {
    "Czechia": "Czech Republic",
    "Democratic Republic of the Congo": "Congo (Kinshasa)",
    "Republic of the Congo": "Congo (Brazzaville)",
    "Eswatini": "Swaziland",
    "Gambia": "The Gambia",
    "Guinea-Bissau": "Guinea Bissau",
    "Hong Kong": "Hong Kong S.A.R.",
    "Macao": "Macau S.A.R",
    "Micronesia": "Federated States of Micronesia",
    "North Macedonia": "Macedonia",
    "Palestinian Territory": "Palestine",
    "The Netherlands": "Netherlands",
    "Timor Leste": "East Timor",
    "U.S. Virgin Islands": "United States Virgin Islands",
    "United States": "United States of America",
    "Vatican": "Vatican (Holy Sea)",
    "Bahamas": "The Bahamas",
    "Cabo Verde": "Cape Verde",
    "Aland Islands": "Aland",
    "Svalbard and Jan Mayen": "Svalbard and Jan Mayen Islands",
    "South Georgia and the South Sandwich Islands": "South Georgia and the Islands",
}


def unit(lat, lon):
    la, lo = math.radians(lat), math.radians(lon)
    return (math.cos(la) * math.cos(lo), math.cos(la) * math.sin(lo), math.sin(la))


def nearest(point, entries):
    """Entry of `entries` [(vec, zone)] with the largest dot product (= the smallest angle)."""
    best, best_dot = None, -2.0
    for vec, zone in entries:
        dot = point[0] * vec[0] + point[1] * vec[1] + point[2] * vec[2]
        if dot > best_dot:
            best, best_dot = zone, dot
    return best


def main(argv):
    src_cities = argv[1] if len(argv) > 1 else SRC_CITIES
    src_zones = argv[2] if len(argv) > 2 else SRC_ZONES
    out_path = argv[3] if len(argv) > 3 else OUT
    with open(src_cities, encoding="utf8") as f:
        geo = json.load(f)
    with open(src_zones, encoding="utf8") as f:
        zmap = json.load(f)

    everywhere = []
    by_country = {}
    for z in zmap:
        tz = z.get("timezone")
        if not tz:
            continue
        item = (unit(z["lat"], z["lng"]), tz)
        everywhere.append(item)
        by_country.setdefault(z["country"], []).append(item)

    zones = sorted({tz for _, tz in everywhere})
    zone_idx = {tz: i for i, tz in enumerate(zones)}
    countries = geo["countries"]
    rows = []
    same = other = 0
    for name, ascii_name, ci, ri, lat, lon in geo["cities"]:
        cname = countries[ci]
        pool = by_country.get(ALIAS.get(cname, cname))
        point = unit(lat, lon)
        if pool:
            tz = nearest(point, pool)
            same += 1
        else:
            tz = nearest(point, everywhere)
            other += 1
        rows.append([name, ascii_name, ci, ri, round(lat, 2), round(lon, 2), zone_idx[tz]])

    doc = {"_source": SOURCE, "_note": "Coordinates feed the time zone only. Rows: name, ascii name ('' when the same), country, region (-1 none), lat, lon, zone.",
           "countries": countries, "regions": geo["regions"], "zones": zones, "cities": rows}
    Path(out_path).parent.mkdir(parents=True, exist_ok=True)
    with open(out_path, "w", encoding="utf8", newline="\n") as f:
        json.dump(doc, f, ensure_ascii=False, separators=(",", ":"))
        f.write("\n")
    print("cities %d (zone from own country %d, from anywhere %d), zones %d -> %s" % (len(rows), same, other, len(zones), out_path))


if __name__ == "__main__":
    main(sys.argv)
