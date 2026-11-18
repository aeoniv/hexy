plugins {
	id("ix64.android.plugin")
}

android {
	namespace = "com.ix64.hexy.ar"
}

dependencies {
	// ARCore, AR-optional: the app installs on phones without it; IxAr.supported() says why not.
	implementation("com.google.ar:core:1.48.0")
	implementation("androidx.core:core-ktx:1.15.0")
}
