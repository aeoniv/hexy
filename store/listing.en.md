# Hexy
## Short Description
A small creature on your phone that links, learns, and senses directly with you.

## Full Description
Hexy is a small creature that lives on your Android phone. It senses the world with the phone's own motion, compass, battery, microphone. The camera opens only inside a shot shared with other Hexys. Hexy links directly with other Hexys near it—there is no server, no account, and no router in between. Hexy learns and teaches skills, shared directly phone-to-phone. A song you put on your phone plays in time on linked phones. Hexy keeps its data on your phone. 

Hexy is completely free, has no ads, and offers no in-app purchases. It operates entirely offline, except for one required model download when you ask it to, and direct phone-to-phone links when near other Hexys. There are no analytics, crash reporting, or user accounts.

### What Hexy needs from your phone, and why
Hexy needs specific permissions to function. You will only be asked to allow these once:
- **Microphone (`RECORD_AUDIO`)**: Needed for sound skills and shared acts with other Hexys.
- **Internet (`INTERNET`)**: Needed solely for a one-time download of a required model. Hexy does not connect to any servers afterward.
- **Location & Bluetooth (`ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`, `BLUETOOTH_ADVERTISE`, `BLUETOOTH_CONNECT`, `BLUETOOTH_SCAN`, `BLUETOOTH`, `BLUETOOTH_ADMIN`)**: Required by Android to allow Hexy to find and link with other Hexys near you directly via Bluetooth and Google Nearby.
- **Wi-Fi (`ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`, `ACCESS_NETWORK_STATE`, `NEARBY_WIFI_DEVICES`)**: Required to enable direct phone-to-phone communication without a router.
- **Camera (`CAMERA`)**: Hexy looks for a face, how upright a body is, and where a hand is. The camera opens only in a shared shot. The clip stays on the phone and goes only to the phones in that shot.
- **Notifications (`POST_NOTIFICATIONS`, `FOREGROUND_SERVICE`)**: When you leave the app, Hexy shows one notice, "Hexy is staying nearby", while it keeps the link to nearby Hexys and reads the phone's motion and compass. Nothing read is sent.
- **Vibrate (`VIBRATE`)**: Used to generate short haptic pulses.
