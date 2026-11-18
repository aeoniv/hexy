---
type: "query"
date: "2026-10-11T01:36:20.011125+00:00"
question: "How does HexyKeepService connect to and sustain the FlyWire connectome ring dynamics (ffbrain-flywire-v2) in the background?"
contributor: "graphify"
outcome: "useful"
source_nodes: ["HexyKeepService", "ffbrain-flywire-v2 Brain Pack", "Ellipsoid Body Azimuth Wedge Mapping", "FlyWire Six Sensory/Readout Lines (D31)"]
---

# Q: How does HexyKeepService connect to and sustain the FlyWire connectome ring dynamics (ffbrain-flywire-v2) in the background?

## Answer

Expanded from original query via vocab: ['keep', 'service', 'connectome', 'flywire', 'ring', 'sensor', 'wedge', 'heading', 'azimuth', 'probe'].

Traversal of the graph connects HexyKeepService (android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/HexyKeepService.kt) to the FlyWire connectome ring (tools/flywire/README.md, packs/ffbrain-flywire-v2/):
1. Background Activation: On app pause, IxMnn dispatches .keep_start(), launching HexyKeepService as a foreground service with connectedDevice type.
2. Continuous Sensor Sampling: HexyKeepService registers SENSOR_DELAY_NORMAL listeners for accelerometer, gyroscope, magnetic field, and gravity, executing .engineAxes() and .beat() in the background.
3. EPG Azimuth Bump Sustenance: The 51 EPG neurons in ffbrain-flywire-v2 are organized into 8 azimuthal wedges (wedge_map) with calibrated recurrent loops (er-mult 2.5, epg-recur-mult 2.5, d7-mult 4.0).
4. Compass Injection: Heading is continuously injected into the EPG wedges as current = 2 * (1 + cos(wedge - bearing)). Background sampling by HexyKeepService ensures this sinusoidal bump maintains coherence (0.691) and does not collapse while the phone is off-screen.
5. Six Sensory Lines (D31): Background motion and sensor beats feed into the 6 lines: Reward, Seeking, Arousal, Calm, Heading, and Company.

## Outcome

- Signal: useful

## Source Nodes

- HexyKeepService
- ffbrain-flywire-v2 Brain Pack
- Ellipsoid Body Azimuth Wedge Mapping
- FlyWire Six Sensory/Readout Lines (D31)