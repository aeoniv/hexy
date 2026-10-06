# Declarations

## Sensitive Permissions & Foreground Services

### Location Permission (Coarse / Fine)
Hexy requires location permissions (`ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`) exclusively to use Android's Bluetooth and Wi-Fi scanning features to discover and link with other nearby phones running Hexy. The user sees Hexy search for and connect to nearby Hexys directly. The app never tracks the user's physical geographic location, and no location data is ever stored or sent to any server.

### Foreground Service (`connectedDevice`)
Manifest: `android_plugin/ixmnn/src/main/AndroidManifest.xml:5` (`FOREGROUND_SERVICE_CONNECTED_DEVICE`), `:4` (`FOREGROUND_SERVICE`) and `:9-11` (service `com.ix64.hexy.mnn.HexyKeepService`, `android:foregroundServiceType="connectedDevice"`, `android:exported="false"`).

Why: when you leave the app, Hexy keeps the direct link between phones over Bluetooth and the Wi-Fi radio (through Google Nearby) and keeps reading motion, compass and gravity, the senses the creature lives by, so it goes on living while the screen is away. The user sees an ongoing notification titled "Hexy" saying "Hexy is staying nearby" (`android_plugin/ixmnn/src/main/res/values/keep_strings.xml:3-4`). The service starts when the app is paused and stops when the app returns to the screen or the task is removed (`scripts/integration/hexy_view.gd:154-161`; `HexyKeepService.kt:264-273`). It reads no camera and no microphone.

### Notifications (`POST_NOTIFICATIONS`)
Manifest: `android_plugin/ixmnn/src/main/AndroidManifest.xml:6`. Used only for the service's notification above (`HexyKeepService.kt:197-204`). Hexy asks for it with the other permissions on the one Allow all tap (`scripts/integration/actions.gd:171,1797`). It is the only notification built in `android_plugin/` (search of `NotificationCompat` and `notify(`).

### Camera (`CAMERA`) and the song file
The camera opens only during a shared shot with other Hexys. The clip stays on the phone and goes only to the phones in that shot, never to a server. A song file the owner puts under the app's songs folder is sent in pieces to the phones linked in that song. Footsteps are read from motion; only the step rate is used and it is never sent. Nothing goes to a server.

## Owner-Supplied Information
The following items are required for the Play Store release but cannot be generated from the codebase. The app owner must supply them:
- **The release key** (for signing the final APK/AAB)
- **The developer account** (to publish the listing)
- **The testers of a closed test** (e-mail lists or Google Groups)
- **Screenshots** (captures of the app running on a device)
- **The feature graphic** (promotional artwork)
- **The content-rating questionnaire** (to be filled out in the Play Console)
- **The target audience** (age group selection in the Play Console)
