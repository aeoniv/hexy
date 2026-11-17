extends RefCounted
## THE MOON'S PLACE (gd6 connect, owner 2026-11-17: compatibility "requires sun and moon") --
## pure: the Moon's apparent geocentric ecliptic longitude at a Julian Day, beside the Sun of
## birth_figure.gd. Meeus, Astronomical Algorithms (2nd ed., 1998), chapter 47: the mean
## elements L', D, M, M', F (47.1-47.5), the eccentricity factor E (47.6), the largest terms of
## table 47.A for the longitude (every term of 2000e-6 deg or more, 34 of 60) and the three
## additive terms A1, A2, L'-F; then the nutation in longitude's main term (-0.00478 sin omega,
## the Sun's own in birth_figure.gd). The terms left out sum to under 0.04 deg; with the UTC day
## standing in for the ephemeris day (delta T ~ 70 s, 0.01 deg of lunar motion) the error is a
## few hundredths of a degree, well under the 0.3 deg asked (a line is 0.9375 deg).
## No clock, no file, no network: same day in, same longitude out, on every phone.

const J2000: float = 2451545.0

## Table 47.A, longitude: [D, M, M', F, coefficient in 1e-6 deg].
const TERMS: Array = [
	[0, 0, 1, 0, 6288774], [2, 0, -1, 0, 1274027], [2, 0, 0, 0, 658314], [0, 0, 2, 0, 213618],
	[0, 1, 0, 0, -185116], [0, 0, 0, 2, -114332], [2, 0, -2, 0, 58793], [2, -1, -1, 0, 57066],
	[2, 0, 1, 0, 53322], [2, -1, 0, 0, 45758], [0, 1, -1, 0, -40923], [1, 0, 0, 0, -34720],
	[0, 1, 1, 0, -30383], [2, 0, 0, -2, 15327], [0, 0, 1, 2, -12528], [0, 0, 1, -2, 10980],
	[4, 0, -1, 0, 10675], [0, 0, 3, 0, 10034], [4, 0, -2, 0, 8548], [2, 1, -1, 0, -7888],
	[2, 1, 0, 0, -6766], [1, 0, -1, 0, -5163], [1, 1, 0, 0, 4987], [2, -1, 1, 0, 4036],
	[2, 0, 2, 0, 3994], [4, 0, 0, 0, 3861], [2, 0, -3, 0, 3665], [0, 1, -2, 0, -2689],
	[2, 0, -1, 2, -2602], [2, -1, -2, 0, 2390], [1, 0, 1, 0, -2348], [2, -2, 0, 0, 2236],
	[0, 1, 2, 0, -2120], [0, 2, 0, 0, -2069],
]


## The Moon's apparent ecliptic longitude, degrees 0..360, at Julian Day `jd`.
static func longitude(jd: float) -> float:
	var t: float = (jd - J2000) / 36525.0
	var t2: float = t * t
	var t3: float = t2 * t
	var t4: float = t3 * t
	var lp: float = 218.3164477 + 481267.88123421 * t - 0.0015786 * t2 + t3 / 538841.0 - t4 / 65194000.0
	var d: float = 297.8501921 + 445267.1114034 * t - 0.0018819 * t2 + t3 / 545868.0 - t4 / 113065000.0
	var m: float = 357.5291092 + 35999.0502909 * t - 0.0001536 * t2 + t3 / 24490000.0
	var mp: float = 134.9633964 + 477198.8675055 * t + 0.0087414 * t2 + t3 / 69699.0 - t4 / 14712000.0
	var f: float = 93.2720950 + 483202.0175233 * t - 0.0036539 * t2 - t3 / 3526000.0 + t4 / 863310000.0
	var e: float = 1.0 - 0.002516 * t - 0.0000074 * t2
	var sum: float = 0.0
	for row: Array in TERMS:
		var arg: float = deg_to_rad(float(row[0]) * d + float(row[1]) * m + float(row[2]) * mp + float(row[3]) * f)
		var k: float = float(row[4])
		var em: int = absi(int(row[1]))
		if em == 1:
			k *= e
		elif em == 2:
			k *= e * e
		sum += k * sin(arg)
	var a1: float = deg_to_rad(119.75 + 131.849 * t)
	var a2: float = deg_to_rad(53.09 + 479264.290 * t)
	sum += 3958.0 * sin(a1) + 1962.0 * sin(deg_to_rad(lp - f)) + 318.0 * sin(a2)
	var omega: float = deg_to_rad(125.04452 - 1934.136261 * t)
	return fposmod(lp + sum / 1000000.0 - 0.00478 * sin(omega), 360.0)
