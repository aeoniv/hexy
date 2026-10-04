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
// The three plugins the port builds (build-order step B2). ixbody, ixvoice and
// ixcap stay in the original: the port has no reader for them.
include(":ixmnn")
include(":ixmesh")
include(":ixloc")
