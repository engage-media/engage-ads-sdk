plugins {
    id("com.android.library") version "8.7.3" apply false
    id("com.android.application") version "8.7.3" apply false
    kotlin("android") version "2.0.21" apply false
}

// Publish the compatibility build under separate coordinates. Never change the
// dependency graph or overwrite the build outputs of the default artifacts.
val legacyAds = providers.gradleProperty("engageLegacy").orNull?.toBooleanStrict() ?: false
allprojects {
    extra["legacyAds"] = legacyAds
    if (legacyAds && this != rootProject) layout.buildDirectory.set(layout.projectDirectory.dir("build/legacy"))
    group = "com.github.engage-media"
    version = "2.0.0-alpha.5"
}
