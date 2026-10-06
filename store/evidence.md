# Evidence

## Table 1: Android Permissions

| Permission | Declared In | Requester | Use / Reader | When in use |
| :--- | :--- | :--- | :--- | :--- |
| `RECORD_AUDIO` | `export_presets.cfg:27`, `addons/ixvoice/export_plugin.gd:48` | `scripts/integration/actions.gd:1295` (`_allow_all()`) | Microphone for sound skill / shared act (`addons/ixvoice/export_plugin.gd:50`) | Only during a skill / shared act |
| `INTERNET` | `tests/android/test_android_manifest.gd:319` | `scripts/integration/actions.gd:1295` | Model download (`scripts/logic/voice/model_fetch.gd:567`) | When requested |
| `ACCESS_COARSE_LOCATION` | `addons/ixloc/export_plugin.gd:60` | `scripts/integration/actions.gd:1295` | Coarse place | Always |
| `BLUETOOTH_ADVERTISE` | `addons/ixmesh/export_plugin.gd:83` | `scripts/integration/actions.gd:1295` | Mesh linking (Android 12+) | Always |
| `BLUETOOTH_CONNECT` | `addons/ixmesh/export_plugin.gd:84` | `scripts/integration/actions.gd:1295` | Mesh linking (Android 12+) | Always |
| `BLUETOOTH_SCAN` | `addons/ixmesh/export_plugin.gd:85` | `scripts/integration/actions.gd:1295` | Mesh linking (Android 12+) | Always |
| `NEARBY_WIFI_DEVICES` | `addons/ixmesh/export_plugin.gd:90` | `scripts/integration/actions.gd:1295` | Mesh linking (Android 12+) | Always |
| `ACCESS_WIFI_STATE` | `addons/ixmesh/export_plugin.gd:87` | `scripts/integration/actions.gd:1295` | Nearby requirements | Always |
| `CHANGE_WIFI_STATE` | `addons/ixmesh/export_plugin.gd:88` | `scripts/integration/actions.gd:1295` | Nearby requirements | Always |
| `ACCESS_NETWORK_STATE` | `addons/ixmesh/export_plugin.gd:89` | `scripts/integration/actions.gd:1295` | Nearby requirements | Always |
| `VIBRATE` | `addons/ixvoice/export_plugin.gd:72` | `scripts/integration/actions.gd:1295` | Haptic pulse | Always |
| `CAMERA` | `addons/ixbody/export_plugin.gd:75` | `scripts/integration/actions.gd:1295` | Face/posture/hands, shared shots | Only during a skill / shared act |
| `ACCESS_FINE_LOCATION` | `addons/ixmesh/export_plugin.gd:92` | `scripts/integration/actions.gd:1295` | Mesh link (Android 10/11) | Always |
| `BLUETOOTH` | `addons/ixmesh/export_plugin.gd:94` | `scripts/integration/actions.gd:1295` | Mesh link (Android 10/11) | Always |
| `BLUETOOTH_ADMIN` | `addons/ixmesh/export_plugin.gd:96` | `scripts/integration/actions.gd:1295` | Mesh link (Android 10/11) | Always |

## Table 2: Network / Data Leaving Phone

| Data | Carrier | Destination | When | Evidence |
| :--- | :--- | :--- | :--- | :--- |
| Model Download (1.7B, 0.8B, 0.6B) | HTTPRequest | HuggingFace (`huggingface.co`), Google Storage (`storage.googleapis.com`) | Only when explicitly requested by user | `scripts/logic/voice/model_store.gd:349,373,396,500`, `scripts/logic/voice/model_fetch.gd:408` |
| Phone-to-Phone Mesh | Google Nearby / Bluetooth / WiFi | Other phones directly near it | When near other phones running Hexy | `tests/mesh/test_no_surprise_network.gd`, `scripts/logic/mesh/wmn.gd` |
| Identity & State ("who", "bits", "moving", "w") | Mesh message | Other phones directly near it | Broadcast | `tests/mesh/test_no_surprise_network.gd` |
| Sync (history, wallet, skills) | Mesh message (`WIRE_KIND_HISTORY`, `WIRE_KIND_WALLET`, `WIRE_KIND_SKILL`) | Other phones directly near it | On mesh connection | `tests/mesh/test_no_surprise_network.gd` |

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

## Table 4: Services and Background Work

| Foreground Service | Type | Notification | Evidence |
| :--- | :--- | :--- | :--- |
| None in this tree yet | connectedDevice | Not in this tree yet | `tests/android/test_android_manifest.gd` |
