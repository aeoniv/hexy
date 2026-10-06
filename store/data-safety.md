# Data Safety

## 1. Data Collection and Security

**Does your app collect or share any of the required user data types?**  
No (to confirm on the form).  
*Reasoning & Evidence:* Hexy does not send any data to a developer server or a third-party server. The only network connections are:
1. Fetching a one-time AI model via HTTPS (`scripts/logic/voice/model_store.gd:349`).
2. Direct phone-to-phone mesh communication using Google Nearby and Bluetooth (`tests/mesh/test_no_surprise_network.gd`).  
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
- *Data:* Voice or sound recordings.
- *Processed only on device?* Yes.
- *Evidence:* Microphone is used for sound skills and shared acts (`addons/ixvoice/export_plugin.gd:50`). Audio is not sent to a server.

**Photos and Videos:**
- *Data:* Photos.
- *Processed only on device?* Yes.
- *Evidence:* Camera is used for face/posture/hands detection and shared shots (`addons/ixbody/export_plugin.gd:75`). Frames are processed on-device and not sent to a server.

**App info and performance:**
- *Data:* Diagnostics, Crash logs.
- *Collected?* No.
- *Evidence:* There is no crash reporting, analytics, or background telemetry (`tests/mesh/test_no_surprise_network.gd`).
