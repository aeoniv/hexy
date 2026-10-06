# Data Safety

## 1. Data Collection and Security

**Does your app collect or share any of the required user data types?**  
No (to confirm on the form).  
*Reasoning & Evidence:* Hexy does not send any data to a developer server or a third-party server. The only network connections are:
1. Fetching a one-time AI model via HTTPS (`scripts/logic/voice/model_store.gd:349`).
2. Direct phone-to-phone mesh communication using Google Nearby and Bluetooth (`scripts/logic/mesh/wmn.gd:6-9`, the transport; `tests/mesh/test_no_surprise_network.gd` pins it).  
*Note on phone-to-phone data:* Google Play's Data Safety form typically states that data sent directly from the device to another user's device without passing through a developer's or third-party's server is not considered "collected" or "shared". This means the correct answer is likely "No", but this needs to be confirmed on the form.

**Is all of the user data collected by your app encrypted in transit?**  
Yes (to confirm on the form).  
*Evidence:* If the direct device-to-device transfers count, Google Nearby Connections handles encryption under the hood. The one-time model download uses HTTPS (`https://...` in `scripts/logic/voice/model_store.gd`).

**Do you provide a way for users to request that their data be deleted?**  
Yes.  
*Evidence:* Uninstalling the app deletes all data kept on the phone, and users can delete a specific saved skill in-app (`scripts/logic/journal/sound_skill_session.gd:134`).

## 2. Data Types

Since no data is technically "collected" or "shared" to servers, these sections in the form might remain unchecked, but if asked about on-device processing:

**Location:**
- *Data:* Approximate Location.
- *Processed only on device?* Yes.
- *Evidence:* Coarse location is required to scan for nearby devices via Bluetooth/Wi-Fi (`addons/ixloc/export_plugin.gd:60`, `addons/ixmesh/export_plugin.gd`). It is not sent to a server.

**Audio:**
- *Data:* Voice or sound recordings, and the audio file the owner puts in the app.
- *Processed only on device?* Yes.
- *Evidence:* Microphone is read for sound skills and shared acts (`scripts/logic/senses/live.gd:120-130`; `RECORD_AUDIO` at `export_presets.cfg:27`). Audio-shaped values are refused by the mesh (`scripts/logic/mesh/act_session.gd:546-549`); no server exists. Audio file the owner puts in the app: sent in pieces to linked phones only. No server.

**Photos and Videos:**
- *Data:* Camera image. Used live inside a shared shot only; the clip is kept on the phone.
- *Processed only on device?* Yes.
- *Evidence:* Camera is read for face presence, upright posture and hand points (`addons/ixbody/export_plugin.gd:75`; `scripts/logic/senses/adapters/ixbody_adapter.gd:39-54`). The picture is reduced to numbers and dropped there (`ixbody_adapter.gd:72-74`). No frame or pose is sent. Camera clip: kept on the phone and sent to the phones of that shot only. No server. The mesh refuses image-shaped values (`scripts/logic/mesh/act_session.gd:546-549`, `scripts/logic/mesh/clean.gd:109-113`).

**Sensors (motion, compass, battery):**
- *Data:* Accelerometer, gyroscope, magnetic field, gravity, battery level. Not a Play data type of its own; listed so the form is answered knowing them.
- *Processed only on device?* Yes for the raw readings. One derived value is sent to nearby phones: the compass heading as one of 8 wedges (`scripts/integration/actions.gd:2056`, `scripts/logic/mesh/wmn.gd:22-26`).
- *Evidence:* motion, magnetic field and gravity through `scripts/logic/senses/motion_seam.gd:31-44` (engine `Input` on screen); battery through `IxMnn.get_battery_level` (`android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/IxMnn.kt:807`, read at `scripts/logic/senses/sensor_oracle.gd:449`); heading in `scripts/logic/senses/heading.gd:79-80`.
- *Off screen:* the foreground service reads accelerometer, gyroscope, magnetic field and gravity (`android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/HexyKeepService.kt:52-56`, registered at `:147`), keeps them in memory, and hands them to the app (`HexyKeepService.kt:64-73`); started at pause and stopped at resume (`scripts/integration/hexy_view.gd:154-161`). It reads no battery and no camera or microphone.

**App info and performance:**
- *Data:* Diagnostics, Crash logs.
- *Collected?* No.
- *Evidence:* There is no crash reporting, analytics, or background telemetry (`tests/mesh/test_no_surprise_network.gd`).
