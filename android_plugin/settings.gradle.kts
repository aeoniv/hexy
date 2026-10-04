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
include(":ixmnn")
include(":ixmesh")
include(":ixloc")
include(":ixbody")
include(":ixvoice")
include(":ixcap")
