# (ixmesh/8) IxMesh sets Nearby's medium lists (phone-to-phone media only, never WIFI_LAN) on the
# options objects of play-services-nearby 19.3.0 by their field names, and checks the result by
# their toString(). A minified app must keep both, or the options fall back to low power (BLE only).
-keepclassmembers class com.google.android.gms.nearby.connection.AdvertisingOptions { <fields>; java.lang.String toString(); }
-keepclassmembers class com.google.android.gms.nearby.connection.DiscoveryOptions { <fields>; java.lang.String toString(); }
-keepclassmembers class com.google.android.gms.nearby.connection.ConnectionOptions { <fields>; java.lang.String toString(); }
-keepclassmembers class com.google.android.gms.nearby.connection.AdvertisingOptions$Builder { <fields>; }
-keepclassmembers class com.google.android.gms.nearby.connection.DiscoveryOptions$Builder { <fields>; }
-keepclassmembers class com.google.android.gms.nearby.connection.ConnectionOptions$Builder { <fields>; }
