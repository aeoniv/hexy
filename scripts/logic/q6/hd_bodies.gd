extends RefCounted
## THE OTHER BODIES OF A HUMAN DESIGN CHART, ON THE PHONE (b184 c). Pure: a Julian Day in,
## geocentric ecliptic longitudes (degrees, equinox of date) out. No network: the birth never
## leaves the phone.
##   Mercury .. Neptune  Paul Schlyter, "How to compute planetary positions" (orbital elements
##                       of date, Kepler's equation, Jupiter/Saturn/Uranus perturbations)
##   Pluto               Schlyter's fitted series (valid 1800-2100)
##   North Node          the true node: Meeus ch. 47 mean node + the five largest periodic terms
##                       (within 0.3 deg of swisseph's osculating node, a third of a line)
##   South Node          North + 180
## The Sun and the Moon stay birth_figure.gd's (Meeus). Checked against pyswisseph
## (tests/data/hd_golden.json) by tests/game/test_hd_profile.gd.

const BODIES: Array[String] = ["mercury", "venus", "mars", "jupiter", "saturn", "uranus", "neptune", "pluto", "north_node", "south_node"]

## [N0, N1, i0, i1, w0, w1, a0, a1, e0, e1, M0, M1] per planet (Schlyter).
const EL: Dictionary = {
	"mercury": [48.3313, 3.24587e-5, 7.0047, 5.00e-8, 29.1241, 1.01444e-5, 0.387098, 0.0, 0.205635, 5.59e-10, 168.6562, 4.0923344368],
	"venus": [76.6799, 2.46590e-5, 3.3946, 2.75e-8, 54.8910, 1.38374e-5, 0.723330, 0.0, 0.006773, -1.302e-9, 48.0052, 1.6021302244],
	"mars": [49.5574, 2.11081e-5, 1.8497, -1.78e-8, 286.5016, 2.92961e-5, 1.523688, 0.0, 0.093405, 2.516e-9, 18.6021, 0.5240207766],
	"jupiter": [100.4542, 2.76854e-5, 1.3030, -1.557e-7, 273.8777, 1.64505e-5, 5.20256, 0.0, 0.048498, 4.469e-9, 19.8950, 0.0830853001],
	"saturn": [113.6634, 2.38980e-5, 2.4886, -1.081e-7, 339.3939, 2.97661e-5, 9.55475, 0.0, 0.055546, -9.499e-9, 316.9670, 0.0334442282],
	"uranus": [74.0005, 1.3978e-5, 0.7733, 1.9e-8, 96.6612, 3.0565e-5, 19.18171, -1.55e-8, 0.047318, 7.45e-9, 142.5905, 0.011725806],
	"neptune": [131.7806, 3.0173e-5, 1.7700, -2.55e-7, 272.8461, -6.027e-6, 30.05826, 3.313e-8, 0.008606, 2.15e-9, 260.2471, 0.005995147],
}


static func _s(deg: float) -> float:
	return sin(deg_to_rad(deg))


static func _c(deg: float) -> float:
	return cos(deg_to_rad(deg))


## Schlyter's day number (days from 2000 Jan 0.0 UT).
static func day(jd: float) -> float:
	return jd - 2451543.5


static func _kepler(m_deg: float, e: float) -> float:
	var m: float = deg_to_rad(fposmod(m_deg, 360.0))
	var ea: float = m + e * sin(m) * (1.0 + e * cos(m))
	for _i in range(30):
		var d: float = (ea - e * sin(ea) - m) / (1.0 - e * cos(ea))
		ea -= d
		if absf(d) < 1e-12:
			break
	return ea


## The Sun's geocentric rectangular ecliptic position (AU), Schlyter's elements.
static func sun_xy(d: float) -> Vector2:
	var w: float = 282.9404 + 4.70935e-5 * d
	var e: float = 0.016709 - 1.151e-9 * d
	var ea: float = _kepler(356.0470 + 0.9856002585 * d, e)
	var xv: float = cos(ea) - e
	var yv: float = sqrt(1.0 - e * e) * sin(ea)
	var v: float = rad_to_deg(atan2(yv, xv))
	var r: float = sqrt(xv * xv + yv * yv)
	return Vector2(r * _c(v + w), r * _s(v + w))


static func _helio(name: String, d: float) -> Vector3:
	var k: Array = EL[name]
	var n: float = k[0] + k[1] * d
	var i: float = k[2] + k[3] * d
	var w: float = k[4] + k[5] * d
	var a: float = k[6] + k[7] * d
	var e: float = k[8] + k[9] * d
	var ea: float = _kepler(k[10] + k[11] * d, e)
	var xv: float = a * (cos(ea) - e)
	var yv: float = a * sqrt(1.0 - e * e) * sin(ea)
	var v: float = rad_to_deg(atan2(yv, xv))
	var r: float = sqrt(xv * xv + yv * yv)
	var xh: float = r * (_c(n) * _c(v + w) - _s(n) * _s(v + w) * _c(i))
	var yh: float = r * (_s(n) * _c(v + w) + _c(n) * _s(v + w) * _c(i))
	var zh: float = r * (_s(v + w) * _s(i))
	if name in ["jupiter", "saturn", "uranus"]:
		var lon: float = rad_to_deg(atan2(yh, xh))
		var lat: float = rad_to_deg(atan2(zh, sqrt(xh * xh + yh * yh)))
		var mj: float = 19.8950 + 0.0830853001 * d
		var ms: float = 316.9670 + 0.0334442282 * d
		var mu: float = 142.5905 + 0.011725806 * d
		match name:
			"jupiter":
				lon += -0.332 * _s(2 * mj - 5 * ms - 67.6) - 0.056 * _s(2 * mj - 2 * ms + 21) + 0.042 * _s(3 * mj - 5 * ms + 21) \
					- 0.036 * _s(mj - 2 * ms) + 0.022 * _c(mj - ms) + 0.023 * _s(2 * mj - 3 * ms + 52) - 0.016 * _s(mj - 5 * ms - 69)
			"saturn":
				lon += 0.812 * _s(2 * mj - 5 * ms - 67.6) - 0.229 * _c(2 * mj - 4 * ms - 2) + 0.119 * _s(mj - 2 * ms - 3) \
					+ 0.046 * _s(2 * mj - 6 * ms - 69) + 0.014 * _s(mj - 3 * ms + 32)
				lat += -0.020 * _c(2 * mj - 4 * ms - 2) + 0.018 * _s(2 * mj - 6 * ms - 49)
			"uranus":
				lon += 0.040 * _s(ms - 2 * mu + 6) + 0.035 * _s(ms - 3 * mu + 33) - 0.015 * _s(mj - mu + 20)
		xh = r * _c(lon) * _c(lat)
		yh = r * _s(lon) * _c(lat)
		zh = r * _s(lat)
	return Vector3(xh, yh, zh)


static func _pluto_helio(d: float) -> Vector3:
	var s: float = 50.03 + 0.033459652 * d
	var p: float = 238.95 + 0.003968789 * d
	var lon: float = 238.9508 + 0.00400703 * d - 19.799 * _s(p) + 19.848 * _c(p) + 0.897 * _s(2 * p) - 4.956 * _c(2 * p) \
		+ 0.610 * _s(3 * p) + 1.211 * _c(3 * p) - 0.341 * _s(4 * p) - 0.190 * _c(4 * p) + 0.128 * _s(5 * p) - 0.034 * _c(5 * p) \
		- 0.038 * _s(6 * p) + 0.031 * _c(6 * p) + 0.020 * _s(s - p) - 0.010 * _c(s - p)
	var lat: float = -3.9082 - 5.453 * _s(p) - 14.975 * _c(p) + 3.527 * _s(2 * p) + 2.157 * _c(2 * p) - 1.276 * _s(3 * p) \
		+ 0.068 * _c(3 * p) - 0.031 * _s(4 * p) + 0.017 * _c(4 * p)
	var r: float = 40.72 + 6.68 * _s(p) + 6.90 * _c(p) - 1.18 * _s(2 * p) - 0.03 * _c(2 * p) + 0.15 * _s(3 * p) - 0.14 * _c(3 * p)
	# the fit is already of the equinox of date (checked against swisseph: 0.02 deg)
	return Vector3(r * _c(lon) * _c(lat), r * _s(lon) * _c(lat), r * _s(lat))


## The true lunar node (Meeus 47.7 + the periodic terms of ch. 47, "true node").
static func true_node(jd: float) -> float:
	var t: float = (jd - 2451545.0) / 36525.0
	var om: float = 125.0445479 - 1934.1362891 * t + 0.0020754 * t * t + t * t * t / 467441.0
	var dd: float = 297.8501921 + 445267.1114034 * t
	var m: float = 357.5291092 + 35999.0502909 * t
	var mp: float = 134.9633964 + 477198.8675055 * t
	var f: float = 93.2720950 + 483202.0175233 * t
	om += -1.4979 * _s(2 * (dd - f)) - 0.1500 * _s(m) - 0.1226 * _s(2 * dd) + 0.1176 * _s(2 * f) + 0.0801 * _s(2 * (mp - f))
	return fposmod(om, 360.0)


## {body: longitude} for the ten bodies at `jd`.
static func longitudes(jd: float) -> Dictionary:
	var d: float = day(jd)
	var sun: Vector2 = sun_xy(d)
	var out: Dictionary = {}
	for b in ["mercury", "venus", "mars", "jupiter", "saturn", "uranus", "neptune"]:
		var h: Vector3 = _helio(b, d)
		out[b] = fposmod(rad_to_deg(atan2(h.y + sun.y, h.x + sun.x)), 360.0)
	var pl: Vector3 = _pluto_helio(d)
	out["pluto"] = fposmod(rad_to_deg(atan2(pl.y + sun.y, pl.x + sun.x)), 360.0)
	out["north_node"] = true_node(jd)
	out["south_node"] = fposmod(out.north_node + 180.0, 360.0)
	return out
