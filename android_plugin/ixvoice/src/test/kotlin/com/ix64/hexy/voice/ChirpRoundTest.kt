package com.ix64.hexy.voice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * (lane ck3) THE ROUND'S READS AND ITS OWN TRAIN. On r8a both phones read the
 * whole window in ONE blocking read, so the train (scheduled after the first
 * read) played after the window and each phone's own sweep was never in its
 * own recording. The reads are now 20 ms chunks, and a train that left the
 * speaker outside the window is said as such, not as "did not hear".
 */
class ChirpRoundTest {
	@Test
	fun aReadAsksForTwentyMillisecondsNeverTheWindow() {
		assertEquals(1920, ChirpMatch.readChunkBytes(0))
		assertEquals(1920, ChirpMatch.readChunkBytes(1280))
		assertEquals(3840, ChirpMatch.readChunkBytes(3840))
		// The pair round's 5.9 s window is 566400 bytes: a read is a few hundredths of it.
		val window = ChirpMatch.RATE * 5900 / 1000 * 2
		assertTrue(ChirpMatch.readChunkBytes(3840) * 100 < window)
	}

	@Test
	fun aTrainInsideOrOutsideItsWindow() {
		// ck1's FIRST_MS 1400 and SECOND_MS 4050 in a 5900 ms window, and (ck4)
		// 2900 and 6650 in 10000 (air_round.gd, covering a 2.5 s bound).
		assertTrue(ChirpMatch.trainInWindow(1400.0, 5900.0))
		assertTrue(ChirpMatch.trainInWindow(4050.0, 5900.0))
		assertTrue(ChirpMatch.trainInWindow(2900.0, 10000.0))
		assertTrue(ChirpMatch.trainInWindow(6650.0, 10000.0))
		assertTrue(10000 <= Chirp.ROUND_MAX_MS)
		// the r8a case: played when the window was already over
		assertFalse(ChirpMatch.trainInWindow(5950.0, 5900.0))
		// the train is 450 ms long: a start 5500 ms in runs past the end
		assertFalse(ChirpMatch.trainInWindow(5500.0, 5900.0))
		assertFalse(ChirpMatch.trainInWindow(-1.0, 5900.0))
	}

	@Test
	fun aRefusalStillSaysWhereTheBestMatchSat() {
		val x = FloatArray(ChirpMatch.RATE * 3)
		val r = java.util.Random(5)
		for (i in x.indices) x[i] = (r.nextGaussian() * 0.01).toFloat()
		val f = ChirpMatch.find(x, true)
		assertFalse(f.ok)
		assertTrue("at ${f.at}", f.at >= 0.0 && f.at < x.size)
	}
}
