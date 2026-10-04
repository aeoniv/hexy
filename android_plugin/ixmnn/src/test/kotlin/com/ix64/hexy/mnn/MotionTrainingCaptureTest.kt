package com.ix64.hexy.mnn

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.cos
import kotlin.math.sin

class MotionTrainingCaptureTest {
    @Test
    fun acceptsEveryContractLabelProvenanceIncludingUnlabeledPerform() {
        // Foreground watching and perform send "unlabeled_perform"; rejecting it
        // made every watch request fail on device with invalid_request.
        for (value in listOf("human_confirmed", "validated_external", "unlabeled_perform")) {
            assertTrue(value, MotionTrainingCapture.validLabelProvenance(value))
        }
        assertFalse(MotionTrainingCapture.validLabelProvenance("model_guess"))
        assertFalse(MotionTrainingCapture.validLabelProvenance(""))
    }

    @Test
    fun buildsExactChannelMajorTensorFromOrderedFixture() {
        val start = 1_000_000_000L
        val timestamps = (0..100).map { start + it * MotionTrainingCapture.TARGET_STEP_NS }
        val accel = timestamps.map { MotionTensorBuilder.TimedVector(it, 1f, 2f, 12.81f) }
        val gyro = timestamps.map { MotionTensorBuilder.TimedVector(it, 0.1f, 0.2f, 0.3f) }
        val gravity = timestamps.map { MotionTensorBuilder.TimedVector(it, 0f, 0f, 9.81f) }

        val result = MotionTensorBuilder.build(accel, gyro, gravity)
        assertTrue(result.message, result.ok)
        val tensor = result.tensor!!
        assertEquals(900, tensor.size)
        for (t in 0 until 100) {
            assertEquals(1f, tensor[0 * 100 + t], 1e-5f)
            assertEquals(2f, tensor[1 * 100 + t], 1e-5f)
            assertEquals(3f, tensor[2 * 100 + t], 1e-4f)
            assertEquals(0.1f, tensor[3 * 100 + t], 1e-5f)
            assertEquals(0.2f, tensor[4 * 100 + t], 1e-5f)
            assertEquals(0.3f, tensor[5 * 100 + t], 1e-5f)
            assertEquals(0f, tensor[6 * 100 + t], 1e-5f)
            assertEquals(0f, tensor[7 * 100 + t], 1e-5f)
            assertEquals(1f, tensor[8 * 100 + t], 1e-5f)
        }
        assertEquals(start + MotionTrainingCapture.TARGET_STEP_NS, result.startElapsedNs)
        assertEquals(start + 100 * MotionTrainingCapture.TARGET_STEP_NS, result.endElapsedNs)
    }

    @Test
    fun rawBytesAreLittleEndianAndStableHash() {
        val tensor = floatArrayOf(1f, -2.5f, 3.25f)
        val bytes = MotionTensorBuilder.toLittleEndianBytes(tensor)
        val decoded = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals(1f, decoded.float, 0f)
        assertEquals(-2.5f, decoded.float, 0f)
        assertEquals(3.25f, decoded.float, 0f)
        assertEquals("03fba948783efb304316e2085b5cc2662aabd78facc05bb7a0cee0aaf7256732",
            MotionTensorBuilder.sha256(bytes))
    }

    @Test
    fun refusesLargeRealSensorGap() {
        val start = 1_000_000_000L
        val normal = (0..100).map {
            MotionTensorBuilder.TimedVector(start + it * MotionTrainingCapture.TARGET_STEP_NS, 0f, 0f, 9.81f)
        }
        val gap = normal.filterIndexed { index, _ -> index !in 30..35 }
        val result = MotionTensorBuilder.build(normal, gap, normal)
        assertFalse(result.ok)
        assertEquals("sensor_gap_too_large", result.errorCode)
    }

    @Test
    fun refusesZeroGravityAndShortOverlap() {
        val start = 1_000_000_000L
        val enough = (0..100).map {
            MotionTensorBuilder.TimedVector(start + it * MotionTrainingCapture.TARGET_STEP_NS, 0f, 0f, 0f)
        }
        val zeroGravity = MotionTensorBuilder.build(enough, enough, enough)
        assertFalse(zeroGravity.ok)
        assertEquals("invalid_gravity", zeroGravity.errorCode)

        val short = enough.take(80)
        val shortResult = MotionTensorBuilder.build(short, short, short)
        assertFalse(shortResult.ok)
        assertEquals("short_motion_window", shortResult.errorCode)
    }

    @Test
    fun contractNamesExactTrainerLayout() {
        val tensor = MotionTrainingCapture.tensorContract()
        assertEquals("float32_le", tensor.getString("dtype"))
        assertEquals("CT1", tensor.getString("layout"))
        assertEquals(9, tensor.getJSONArray("shape").getInt(0))
        assertEquals(100, tensor.getJSONArray("shape").getInt(1))
        assertEquals(1, tensor.getJSONArray("shape").getInt(2))
        assertEquals("linear_accel_x", tensor.getJSONArray("channels").getString(0))
        assertEquals("gravity_unit_z", tensor.getJSONArray("channels").getString(8))
    }

    @Test
    fun selectsActivityAtEarlyMiddleAndLatePositions() {
        val early = buildWithPulse(10..30, Pulse.LINEAR)
        val middle = buildWithPulse(75..95, Pulse.GYRO)
        val late = buildWithPulse(145..165, Pulse.LINEAR)

        assertTrue(early.ok); assertTrue(middle.ok); assertTrue(late.ok)
        assertEquals(timestamp(10), early.startElapsedNs)
        assertEquals(timestamp(75), middle.startElapsedNs)
        assertEquals(timestamp(76), late.startElapsedNs)
        assertTrue(early.linearAccelStdNorm > 0.5)
        assertTrue(middle.gyroStdNorm > 0.2)
        assertEquals(MotionTrainingCapture.WINDOW_SPAN_NS,
            early.endElapsedNs - early.startElapsedNs)
    }

    @Test
    fun stationaryTieSelectsLatestWindow() {
        val result = buildWithPulse(IntRange.EMPTY, Pulse.LINEAR)
        assertTrue(result.message, result.ok)
        assertEquals(timestamp(76), result.startElapsedNs)
        assertEquals(0.0, result.activityScore, 1e-7)
        assertEquals(77, result.candidateCount)
    }

    @Test
    fun orientationTravelCanSelectWindowWithoutLinearAcceleration() {
        val indices = 0..175
        val gravity = indices.map { index ->
            val phase = when {
                index < 20 -> 0.0
                index > 40 -> Math.PI / 2.0
                else -> (index - 20) * Math.PI / 40.0
            }
            MotionTensorBuilder.TimedVector(timestamp(index),
                (9.81 * sin(phase)).toFloat(), 0f, (9.81 * cos(phase)).toFloat())
        }
        val accel = gravity.map { it.copy() }
        val gyro = indices.map { MotionTensorBuilder.TimedVector(timestamp(it), 0f, 0f, 0f) }

        val result = MotionTensorBuilder.build(accel, gyro, gravity)
        assertTrue(result.message, result.ok)
        assertEquals(timestamp(20), result.startElapsedNs)
        assertEquals(0.0, result.linearAccelStdNorm, 1e-6)
        assertTrue(result.gravityPathRadians > 1.4)
    }

    @Test
    fun fifteenSecondObservationBuildStaysBelowFinalizeDeadline() {
        val indices = 0..750
        val gravity = indices.map { MotionTensorBuilder.TimedVector(timestamp(it), 0f, 0f, 9.81f) }
        val accel = indices.map { index ->
            val x = if (index in 300..340) if (index % 2 == 0) 3f else -3f else 0f
            MotionTensorBuilder.TimedVector(timestamp(index), x, 0f, 9.81f)
        }
        val gyro = indices.map { MotionTensorBuilder.TimedVector(timestamp(it), 0f, 0f, 0f) }
        val started = System.nanoTime()
        val result = MotionTensorBuilder.build(accel, gyro, gravity)
        val elapsedMs = (System.nanoTime() - started) / 1_000_000L

        assertTrue(result.message, result.ok)
        assertEquals(652, result.candidateCount)
        assertTrue("15 second selection took ${elapsedMs}ms", elapsedMs < 5_000L)
    }

    // ---- motion_onset window policy -------------------------------------------------

    @Test
    fun windowPolicyIsOptInAndOnlyLegalForUnlabeledLiveWatching() {
        // Absent policy stays exactly today's behaviour.
        assertEquals(MotionTrainingCapture.WINDOW_POLICY_DEFAULT,
            MotionTrainingCapture.normalizeWindowPolicy(""))
        assertTrue(MotionTrainingCapture.windowPolicyAllowed("", "human_confirmed", "live"))
        assertTrue(MotionTrainingCapture.windowPolicyAllowed("default", "human_confirmed", "recording_heldout"))
        assertTrue(MotionTrainingCapture.windowPolicyAllowed("motion_onset", "unlabeled_perform", "live"))
        // A human-labelled or replayed trial may never use the onset source.
        assertFalse(MotionTrainingCapture.windowPolicyAllowed("motion_onset", "human_confirmed", "live"))
        assertFalse(MotionTrainingCapture.windowPolicyAllowed("motion_onset", "validated_external", "live"))
        assertFalse(MotionTrainingCapture.windowPolicyAllowed("motion_onset", "unlabeled_perform", "recording_heldout"))
        assertFalse(MotionTrainingCapture.windowPolicyAllowed("sliding_blocks", "unlabeled_perform", "live"))
        assertFalse(MotionTrainingCapture.knownWindowPolicy("motion-onset"))
    }

    @Test
    fun defaultPolicySelectionIsUnchangedByteForByte() {
        // Guards the contract promise: nothing about the lesson/training path moved.
        val result = buildWithPulse(40..70, Pulse.LINEAR)
        assertTrue(result.message, result.ok)
        assertEquals(timestamp(40), result.startElapsedNs)
        assertEquals("08fbb6343ab8298ac36e73bd8c570a3827f9f3ff844523b6970567b05da754d6",
            MotionTensorBuilder.sha256(MotionTensorBuilder.toLittleEndianBytes(result.tensor!!)))
        assertEquals(MotionTrainingCapture.WINDOW_SELECTION_POLICY, "max-motion-energy-v1")
    }

    @Test
    fun gestureFullyInsideYieldsOneWindowContainingIt() {
        val session = MotionOnsetSession()
        val windows = drive(session, 0..500) { index -> if (index in 150..240) shake(index) else still() }
        assertEquals(1, windows.size)
        val window = windows[0]
        assertEquals("returned_to_baseline", window.ready.endReason)
        assertTrue(window.ready.observationStartElapsedNs <= timestamp(150))
        assertTrue(window.ready.observationEndElapsedNs >= timestamp(240))
        assertTrue(window.result.message, window.result.ok)
        // The selected 1.98 s window overlaps the gesture, not the quiet tail.
        assertTrue(window.result.startElapsedNs < timestamp(240))
        assertTrue(window.result.endElapsedNs > timestamp(150))
        assertTrue(window.result.activityScore > 1.0)
    }

    @Test
    fun gestureStraddlingAFixedBlockBoundaryStaysWhole() {
        // 3.7 s blocks at 50 Hz land on index 185; the old source split this gesture.
        val session = MotionOnsetSession()
        val windows = drive(session, 0..520) { index -> if (index in 160..215) shake(index) else still() }
        assertEquals(1, windows.size)
        val window = windows[0]
        assertTrue("window must span the whole gesture across the old boundary",
            window.ready.observationStartElapsedNs <= timestamp(160) &&
                window.ready.observationEndElapsedNs >= timestamp(215))
        assertTrue(window.result.message, window.result.ok)
        assertTrue(window.result.startElapsedNs <= timestamp(160))
        assertTrue(window.result.endElapsedNs >= timestamp(215))
    }

    @Test
    fun twoGesturesSeparatedByQuietYieldTwoBoundedWindows() {
        val session = MotionOnsetSession()
        val windows = drive(session, 0..900) { index ->
            if (index in 150..210 || index in 600..660) shake(index) else still()
        }
        assertEquals(2, windows.size)
        assertTrue(windows[0].ready.observationEndElapsedNs < windows[1].ready.observationStartElapsedNs)
        assertTrue(windows[0].ready.onsetElapsedNs in timestamp(140)..timestamp(160))
        assertTrue(windows[1].ready.onsetElapsedNs in timestamp(590)..timestamp(610))
        for (window in windows) assertTrue(window.result.message, window.result.ok)
    }

    @Test
    fun longStillnessEmitsNothingAndLeaksNothing() {
        val session = MotionOnsetSession()
        val windows = drive(session, 0..1500) { still() }
        assertTrue(windows.isEmpty())
        assertEquals(MotionOnsetSession.Phase.ARMED, session.phase)
    }

    @Test
    fun slowOrientationDriftDoesNotFalseTrigger() {
        // A quarter turn spread over 6 s plus a slow postural sway: real motion,
        // but no gesture. Steady rotation has near-zero gyro std by construction.
        val session = MotionOnsetSession()
        val windows = drive(session, 0..800) { index ->
            val phase = (index.coerceIn(200, 500) - 200) * (Math.PI / 2.0) / 300.0
            Triple(
                floatArrayOf((9.81 * sin(phase)).toFloat() + 0.02f, 0f, (9.81 * cos(phase)).toFloat()),
                floatArrayOf(0f, 0.26f / 6f, 0f),
                floatArrayOf((9.81 * sin(phase)).toFloat(), 0f, (9.81 * cos(phase)).toFloat()),
            )
        }
        assertTrue("slow drift must not look like a gesture", windows.isEmpty())
    }

    @Test
    fun continuousShakingIsBoundedAndOnlyRearmsAfterQuiet() {
        val session = MotionOnsetSession()
        val windows = drive(session, 0..1200) { index ->
            if (index in 150..800) shake(index) else still()
        }
        assertEquals(1, windows.size)
        val window = windows[0]
        assertEquals("max_active_span", window.ready.endReason)
        val span = window.ready.observationEndElapsedNs - window.ready.observationStartElapsedNs
        assertTrue("observation stayed bounded: $span",
            span <= MotionOnsetSession.PRE_ROLL_NS + MotionOnsetSession.MAX_ACTIVE_NS +
                MotionOnsetSession.POST_ROLL_NS + MotionTrainingCapture.TARGET_STEP_NS)
        assertTrue(window.result.message, window.result.ok)
        // Shaking continues well past the emission, so the detector refuses to re-arm
        // until quiet returns; the quiet tail then re-arms without firing again.
        assertEquals(MotionOnsetSession.Phase.ARMED, session.phase)
    }

    @Test
    fun sensorGapInsideTheSpanStillObeysTheExistingGapRule() {
        val session = MotionOnsetSession()
        val windows = drive(session, 0..500, dropGyro = 300..305) { index ->
            if (index in 150..240) shake(index) else still()
        }
        assertEquals(1, windows.size)
        val result = windows[0].result
        // 120 ms of missing gyro is beyond the 80 ms interpolation bound, so the
        // affected candidate windows are refused, exactly as for a normal capture.
        assertTrue(result.message, result.ok)
        assertTrue(result.endElapsedNs <= timestamp(300) || result.startElapsedNs >= timestamp(305))
    }

    @Test
    fun clearDuringCollectingReleasesEverything() {
        val session = MotionOnsetSession()
        var cleared = false
        drive(session, 0..400) { index ->
            if (!cleared && session.phase == MotionOnsetSession.Phase.COLLECTING) {
                session.clear(); cleared = true
            }
            if (index in 150..300) shake(index) else still()
        }
        assertTrue("a gesture must have reached COLLECTING", cleared)
        assertEquals(MotionOnsetSession.Phase.ARMED, session.phase)
    }

    @Test
    fun onsetObservationStaysWellInsideTheSelectionCostBound() {
        val session = MotionOnsetSession()
        val started = System.nanoTime()
        val windows = drive(session, 0..1200) { index -> if (index in 150..800) shake(index) else still() }
        val elapsedMs = (System.nanoTime() - started) / 1_000_000L
        assertEquals(1, windows.size)
        // The bounded observation is far cheaper than the 15 s worst case that
        // fifteenSecondObservationBuildStaysBelowFinalizeDeadline pins.
        assertTrue(windows[0].result.candidateCount < 652)
        assertTrue("onset drive + build took ${elapsedMs}ms", elapsedMs < 5_000L)
    }

    private class Emitted(val ready: MotionOnsetSession.Ready, val result: MotionTensorBuilder.Result)

    private fun still(): Triple<FloatArray, FloatArray, FloatArray> = Triple(
        floatArrayOf(0f, 0f, 9.81f), floatArrayOf(0f, 0f, 0f), floatArrayOf(0f, 0f, 9.81f))

    private fun shake(index: Int): Triple<FloatArray, FloatArray, FloatArray> {
        val sign = if (index % 2 == 0) 1f else -1f
        return Triple(
            floatArrayOf(4f * sign, 0f, 9.81f), floatArrayOf(0f, 0f, 1.2f * sign),
            floatArrayOf(0f, 0f, 9.81f))
    }

    private fun drive(
        session: MotionOnsetSession,
        indices: IntRange,
        dropGyro: IntRange = IntRange.EMPTY,
        sample: (Int) -> Triple<FloatArray, FloatArray, FloatArray>,
    ): List<Emitted> {
        val emitted = mutableListOf<Emitted>()
        for (index in indices) {
            val now = timestamp(index)
            val (accel, gyro, gravity) = sample(index)
            for (ready in listOfNotNull(
                session.offer(MotionOnsetSession.KIND_GRAVITY, now, gravity[0], gravity[1], gravity[2]),
                if (index in dropGyro) null
                else session.offer(MotionOnsetSession.KIND_GYROSCOPE, now, gyro[0], gyro[1], gyro[2]),
                session.offer(MotionOnsetSession.KIND_ACCELEROMETER, now, accel[0], accel[1], accel[2]),
            )) {
                emitted += Emitted(ready, MotionTensorBuilder.build(
                    ready.accelerometer, ready.gyroscope, ready.gravity))
            }
        }
        return emitted
    }

    private enum class Pulse { LINEAR, GYRO }

    private fun buildWithPulse(active: IntRange, kind: Pulse): MotionTensorBuilder.Result {
        val indices = 0..175
        val gravity = indices.map { MotionTensorBuilder.TimedVector(timestamp(it), 0f, 0f, 9.81f) }
        val accel = indices.map { index ->
            val x = if (kind == Pulse.LINEAR && index in active) {
                if (index % 2 == 0) 4f else -4f
            } else 0f
            MotionTensorBuilder.TimedVector(timestamp(index), x, 0f, 9.81f)
        }
        val gyro = indices.map { index ->
            val z = if (kind == Pulse.GYRO && index in active) {
                if (index % 2 == 0) 1f else -1f
            } else 0f
            MotionTensorBuilder.TimedVector(timestamp(index), 0f, 0f, z)
        }
        return MotionTensorBuilder.build(accel, gyro, gravity)
    }

    private fun timestamp(index: Int): Long = 1_000_000_000L +
        index * MotionTrainingCapture.TARGET_STEP_NS
}
