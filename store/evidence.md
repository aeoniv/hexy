# Evidence

## Table 1: Android Permissions

| Permission | Declared In | Requester | Use / Reader | When in use |
| :--- | :--- | :--- | :--- | :--- |
| `RECORD_AUDIO` | `export_presets.cfg:27` (the one declaration; `addons/ixvoice/export_plugin.gd:44-48` says so in a comment) | `scripts/integration/actions.gd:1797` (`_allow_all()`; list `DECLARED` at `:169-176`) | Microphone opened by `open_mic()` (`scripts/logic/senses/live.gd:120-130`) | While a sound skill or shared act asks for it (`scripts/integration/actions.gd:177-181`) |
| `INTERNET` | `export_presets.cfg:28` | not asked at runtime (a normal permission, no dialog) | Model download (`scripts/logic/voice/model_fetch.gd:471`) | When requested |
| `ACCESS_COARSE_LOCATION` | `addons/ixloc/export_plugin.gd:60` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Coarse place | Always |
| `BLUETOOTH_ADVERTISE` | `addons/ixmesh/export_plugin.gd:83` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Mesh linking (Android 12+) | Always |
| `BLUETOOTH_CONNECT` | `addons/ixmesh/export_plugin.gd:84` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Mesh linking (Android 12+) | Always |
| `BLUETOOTH_SCAN` | `addons/ixmesh/export_plugin.gd:85` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Mesh linking (Android 12+) | Always |
| `NEARBY_WIFI_DEVICES` | `addons/ixmesh/export_plugin.gd:90` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Mesh linking (Android 12+) | Always |
| `ACCESS_WIFI_STATE` | `addons/ixmesh/export_plugin.gd:87` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Nearby requirements | Always |
| `CHANGE_WIFI_STATE` | `addons/ixmesh/export_plugin.gd:88` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Nearby requirements | Always |
| `ACCESS_NETWORK_STATE` | `addons/ixmesh/export_plugin.gd:89` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Nearby requirements | Always |
| `VIBRATE` | `addons/ixvoice/export_plugin.gd:72` | not asked (a normal permission) | Haptic pulse | Always |
| `CAMERA` | `addons/ixbody/export_plugin.gd:75` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Face presence, upright body, hand points, read on the phone (`scripts/logic/senses/adapters/ixbody_adapter.gd:39-54`) | Only after `arm()` is called by a caller (`ixbody_adapter.gd:96-97,417`) |
| `ACCESS_FINE_LOCATION` | `addons/ixmesh/export_plugin.gd:92` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Mesh link (Android 10/11) | Always |
| `BLUETOOTH` | `addons/ixmesh/export_plugin.gd:94` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Mesh link (Android 10/11) | Always |
| `BLUETOOTH_ADMIN` | `addons/ixmesh/export_plugin.gd:96` | `scripts/integration/actions.gd:1797` (`DECLARED` `:169-176`) | Mesh link (Android 10/11) | Always |
| `POST_NOTIFICATIONS` | `android_plugin/ixmnn/src/main/AndroidManifest.xml:6` | `scripts/integration/actions.gd:1797` (`DECLARED` `"notifications"`, `:171`) | The foreground service's ongoing notice (`HexyKeepService.kt:197-204`) | While the app is off screen |
| `FOREGROUND_SERVICE` | `android_plugin/ixmnn/src/main/AndroidManifest.xml:4` | not asked (a normal permission) | Lets `HexyKeepService` run in the foreground | While the app is off screen |
| `FOREGROUND_SERVICE_CONNECTED_DEVICE` | `android_plugin/ixmnn/src/main/AndroidManifest.xml:5` | not asked (a normal permission) | The service's type `connectedDevice` (`:9-11`) | While the app is off screen |

## Table 2: Network / Data Leaving Phone

| Data | Carrier | Destination | When | Evidence |
| :--- | :--- | :--- | :--- | :--- |
| Model Download (1.7B, 0.8B, 0.6B) | HTTPRequest | HuggingFace (`huggingface.co`), Google Storage (`storage.googleapis.com`) | Only when explicitly requested by user | `scripts/logic/voice/model_store.gd:349,373,396,500`, `scripts/logic/voice/model_fetch.gd:408` |
| Phone-to-Phone Mesh | Google Nearby / Bluetooth / WiFi | Other phones directly near it | When near other phones running Hexy | `scripts/logic/mesh/wmn.gd:6-9` (transport); `tests/mesh/test_no_surprise_network.gd` (test) |
| Identity & State ("who", figure bits, "moving", "w" = compass wedge 0-7, "sk" skill names) | Mesh message (`WIRE_KIND`, `wmn.gd:118`) | Other phones directly near it | Each figure and every 2 s heartbeat | `scripts/logic/mesh/wmn.gd:22-30,1062-1064`; wedge set at `scripts/integration/actions.gd:2056`, `scripts/logic/mesh/mesh.gd:205-209` |
| Sync (history, wallet, skills) | Mesh message (`WIRE_KIND_HISTORY`, `WIRE_KIND_WALLET`, `WIRE_KIND_SKILL`; `wmn.gd:125,134,135`) | Other phones directly near it | On mesh connection | `scripts/logic/mesh/wmn.gd:134-135,1142,1147` |

| Camera frames, pose or hand points | none | Not sent anywhere | Never | Image-shaped parts refused: `scripts/logic/mesh/act_session.gd:546-549`, `scripts/logic/mesh/clean.gd:109-113`; JPEG reduced to 256 numbers and dropped: `ixbody_adapter.gd:72-74` |
| Raw motion, compass, gravity, battery readings | none | Not sent anywhere | Never | No send path found in `scripts/logic/mesh` (the compass leaves only as the wedge above) |

**Not present:** Analytics, advertising, crash reporting, account, server. Hexy operates entirely offline except for the one-time model download and direct phone-to-phone links. Birth figure is never sent.

## Table 3: Local Storage (kept on phone)

| File | Writer | Deletable / Exportable | Evidence |
| :--- | :--- | :--- | :--- |
| `skills.json` | `scripts/logic/journal/skill_store.gd:14` | Only by uninstalling | `scripts/logic/journal/skill_store.gd:14` |
| `practice_log.json` | `scripts/logic/journal/practice_log.gd:9` | Only by uninstalling | `scripts/logic/journal/practice_log.gd:9` |
| `leave.json` | `scripts/integration/actions.gd:252` | Only by uninstalling | `scripts/integration/actions.gd:252` |
| `needs.json` | `scripts/integration/actions.gd:254` | Only by uninstalling | `scripts/integration/actions.gd:254` |
| `places.json` | `scripts/integration/actions.gd:229` | Only by uninstalling | `scripts/integration/actions.gd:229` |
| `hexy.cfg` (Settings) | `scripts/integration/config.gd:33` | Config JSON export (`scripts/integration/config.gd:406`) | `scripts/integration/config.gd:33` |
| `birth.json` | `scripts/integration/tick_time.gd:73` | Only by uninstalling | `scripts/integration/tick_time.gd:73` |
| `models/` (Downloaded Models) | `scripts/logic/voice/model_store.gd:140` | Only by uninstalling | `scripts/logic/voice/model_store.gd:140` |
| `lines_history.json` | `scripts/logic/journal/lines_history.gd:30` | Only by uninstalling | `scripts/logic/journal/lines_history.gd:30` |
| `receipts.json` | `scripts/logic/journal/receipts.gd:6` | Only by uninstalling | `scripts/logic/journal/receipts.gd:6` |
| `ledger.json` | `scripts/logic/mesh/ledger.gd:43` | Only by uninstalling | `scripts/logic/mesh/ledger.gd:43` |
| `device_key.pem` | `scripts/logic/mesh/ledger.gd:50` | Only by uninstalling | `scripts/logic/mesh/ledger.gd:50` |
| `identity.cfg` | `scripts/logic/mesh/identity.gd:10` | Only by uninstalling | `scripts/logic/mesh/identity.gd:10` |
| `consents.json` | `scripts/logic/senses/consents.gd:56` | Only by uninstalling | `scripts/logic/senses/consents.gd:56` |

**Deletion note:** A specific skill session can be deleted via `delete_skill()` (`scripts/logic/journal/sound_skill_session.gd:134`). All other files and overall data are deleted by uninstalling the app. 

## Table 4: Sensors Read

| Sensor | Read by | Kept / sent | Evidence |
| :--- | :--- | :--- | :--- |
| Accelerometer, gyroscope, magnetic field, gravity (app on screen) | engine `Input` through one seam | In memory on the phone; not sent | `scripts/logic/senses/motion_seam.gd:31-44` |
| Same four (app off screen) | `HexyKeepService`, `SENSOR_DELAY_NORMAL` | In memory on the phone, handed to the app as JSON; not sent | `android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/HexyKeepService.kt:52-56,64-73,140-148` |
| Compass heading | `Heading` node from magnetic field and gravity | Heading on the phone; the 8-wedge value goes to nearby Hexys | `scripts/logic/senses/heading.gd:79-80`; `scripts/integration/actions.gd:2056` |
| Battery level | `IxMnn.get_battery_level` | In memory; not sent | `android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/IxMnn.kt:807-818`; `scripts/logic/senses/sensor_oracle.gd:449` |
| Camera | `IxBody` signals into `IxBodyAdapter` | Numbers only, on the phone; no frame or pose leaves | `scripts/logic/senses/adapters/ixbody_adapter.gd:39-54,72-74` |
| Microphone | `AudioStreamMicrophone` on a muted bus | On the phone; audio-shaped values refused by the mesh | `scripts/logic/senses/live.gd:120-130`; `scripts/logic/mesh/act_session.gd:546-549` |

## Table 5: Services and Background Work

| Foreground Service | Type | Notification | Evidence |
| :--- | :--- | :--- | :--- |
| `com.ix64.hexy.mnn.HexyKeepService`, not exported | `connectedDevice` | Ongoing, title "Hexy", text "Hexy is staying nearby" (`POST_NOTIFICATIONS` declared) | Manifest `android_plugin/ixmnn/src/main/AndroidManifest.xml:4-6,9-11`; notice built at `HexyKeepService.kt:197-204`; strings `android_plugin/ixmnn/src/main/res/values/keep_strings.xml:3-4`; started at pause and stopped at resume `scripts/integration/hexy_view.gd:154-161` |

**Not proved from this tree:** that the app runs correctly with the notification refused (the code logs the refusal, `HexyKeepService.kt:205-212`); that "moving" and the figure's bits are free of camera or sensor influence beyond what is listed; who calls `IxBodyAdapter.arm()` in a build run.
