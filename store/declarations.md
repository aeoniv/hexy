# Declarations

## Sensitive Permissions & Foreground Services

### Location Permission (Coarse / Fine)
Hexy requires location permissions (`ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`) exclusively to use Android's Bluetooth and Wi-Fi scanning features to discover and link with other nearby phones running Hexy. The user sees Hexy search for and connect to nearby Hexys directly. The app never tracks the user's physical geographic location, and no location data is ever stored or sent to any server.

### Foreground Service (`connectedDevice`)
*Note: This foreground service type is being added and may not yet be fully implemented in the current tree.*
Hexy uses a foreground service of type `connectedDevice` to maintain the direct phone-to-phone mesh link with nearby devices even when the app is briefly minimized. The user sees an ongoing notification that Hexy is actively connected to other nearby Hexys, ensuring that shared acts and skills are not unexpectedly interrupted.

## Owner-Supplied Information
The following items are required for the Play Store release but cannot be generated from the codebase. The app owner must supply them:
- **The release key** (for signing the final APK/AAB)
- **The developer account** (to publish the listing)
- **The testers of a closed test** (e-mail lists or Google Groups)
- **Screenshots** (captures of the app running on a device)
- **The feature graphic** (promotional artwork)
- **The content-rating questionnaire** (to be filled out in the Play Console)
- **The target audience** (age group selection in the Play Console)
