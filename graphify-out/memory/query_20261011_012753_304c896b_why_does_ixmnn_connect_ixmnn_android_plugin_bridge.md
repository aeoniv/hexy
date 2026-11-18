---
type: "query"
date: "2026-10-11T01:27:53.855436+00:00"
question: "Why does IxMnn connect IxMnn Android Plugin Bridge to Learning Dataset JSON Parser, Android Sensor Capture Platform, Microphone Audio Capture Pipeline, Q6 Connectome State & Figure Engine, and FlyWire Azimuth & Line Mapping?"
contributor: "graphify"
outcome: "useful"
source_nodes: ["IxMnn", "LearningDatasetParser", "SensorCaptureService", "AudioCapture", "HexyKeepService"]
---

# Q: Why does IxMnn connect IxMnn Android Plugin Bridge to Learning Dataset JSON Parser, Android Sensor Capture Platform, Microphone Audio Capture Pipeline, Q6 Connectome State & Figure Engine, and FlyWire Azimuth & Line Mapping?

## Answer

Expanded from original query via vocab: ['ixmnn', 'learning', 'dataset', 'sensor', 'capture', 'audio', 'connectome', 'bridge', 'engine', 'pipeline', 'platform', 'parser'].

Traversal reveals IxMnn (degree 131, betweenness 0.180) in android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/IxMnn.kt serves as the unified native GodotPlugin singleton bridge that coordinates Godot engine signals with low-level Android hardware and native C++ MNN runtimes:
1. Godot Android Plugin Lifecycle: Extends GodotPlugin, managing lifecycle transitions (onMainPause, onMainResume, onMainDestroy).
2. Q6 Connectome Engine: Dispatches .q6_step(), .q6_state(), .q6_inject(), and .q6_embed() to drive the 64-vertex fly connectome state machine in real time.
3. Sensor Capture Platform: Manages SensorCaptureService and AndroidSensorCapturePlatform, capturing accelerometer, gyroscope, gravity, and magnetometer readings.
4. FlyWire Azimuth & HexyKeepService: Manages .keep_start() and .keep_sensors() to keep connectome stepping and azimuth alive in the background via HexyKeepService.
5. Microphone Audio Capture & MicGate: Binds AudioCapture and controls listening state via MicGate.
6. Learning Dataset Parser & Temporal Trainer: Bridges LearningTrainingService and LearningDatasetParser for on-device motion training.

## Outcome

- Signal: useful

## Source Nodes

- IxMnn
- LearningDatasetParser
- SensorCaptureService
- AudioCapture
- HexyKeepService