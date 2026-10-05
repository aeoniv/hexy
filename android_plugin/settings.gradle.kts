pluginManagement {
	repositories {
		google()
		mavenCentral()
		gradlePluginPortal()
	}
}
dependencyResolutionManagement {
	repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
	repositories {
		google()
		mavenCentral()
	}
}

rootProject.name = "ixhexy"
// The plugins the port builds: ixmnn, ixmesh, ixloc (build-order step B2) and
// the original's voice (ixvoice) and body (ixbody), carried by slice pv1.
// ixcap stays in the original.
include(":ixmnn")
include(":ixmesh")
include(":ixloc")
include(":ixvoice")
include(":ixbody")
