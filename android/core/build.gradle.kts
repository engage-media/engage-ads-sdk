plugins {
    id("com.android.library")
    kotlin("android")
    `maven-publish`
    signing
}

val legacyAds: Boolean by project

android {
    namespace = "com.engage.ads"
    compileSdk = 35

    sourceSets["main"].java.srcDir(if (legacyAds) "src/legacy/kotlin" else "src/current/kotlin")
    if (legacyAds) {
        sourceSets["main"].assets.srcDir("src/legacy/assets")
        sourceSets["main"].resources.srcDir("src/legacy/resources")
        sourceSets["test"].java.srcDir("src/legacyTest/kotlin")
        sourceSets["test"].resources.srcDir("src/legacyTest/resources")
    }

    buildFeatures { buildConfig = true }
    buildTypes {
        getByName("debug") {
            // Only the local emulator probe may force the Fire TV privacy path.
            val simulate = providers.gradleProperty("engageSimulateFireTv").orNull == "true"
            buildConfigField("boolean", "SIMULATE_FIRE_TV", simulate.toString())
        }
    }
    defaultConfig {
        buildConfigField("boolean", "SIMULATE_FIRE_TV", "false")
        minSdk = if (legacyAds) 22 else 24
        consumerProguardFiles("consumer-rules.pro")
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }

    testOptions {
        unitTests.isIncludeAndroidResources = true
        unitTests.all {
            // Use the same Maven Central endpoint as Gradle for Robolectric's Android runtimes.
            it.systemProperty("robolectric.dependency.repo.url", "https://repo.maven.apache.org/maven2")
        }
    }
    publishing { singleVariant("release") { withSourcesJar(); withJavadocJar() } }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    api("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("com.squareup.okhttp3:okhttp:4.12.0")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.media3:media3-exoplayer:1.5.1")
    implementation("androidx.media3:media3-exoplayer-hls:1.5.1")
    implementation("androidx.media3:media3-ui:1.5.1")
    if (legacyAds) {
        implementation("com.squareup.okhttp3:okhttp-tls:4.12.0")
        // tv-ads 1.0.0 pulls Glide 4.11 whose NotificationTarget fails target 35 lint.
        implementation("com.github.bumptech.glide:glide:4.16.0")
        // Last IMA supporting Android 5.1. Fail resolution if the host tries to upgrade it.
        implementation("com.google.ads.interactivemedia.v3:interactivemedia:3.37.0") {
            version { strictly("3.37.0") }
        }
    } else {
        implementation("com.google.ads.interactivemedia.v3:interactivemedia:3.40.0")
    }

    testImplementation(kotlin("test"))
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.9.0")
    testImplementation("com.squareup.okhttp3:mockwebserver:4.12.0")
    testImplementation("org.robolectric:robolectric:4.14.1")
}

// The root packaging workflow supplies the canonical shared/mraid/mraid.js here.
// Keeping the copy explicit prevents either Android artifact from drifting from iOS.
val syncMraidBridge by tasks.registering(Copy::class) {
    val canonical = layout.projectDirectory.file("../../shared/mraid/mraid.js")
    onlyIf { canonical.asFile.exists() }
    from(canonical)
    into(layout.buildDirectory.dir("generated/mraid"))
}
android.sourceSets["main"].resources.srcDir(layout.buildDirectory.dir("generated/mraid"))
tasks.named("preBuild").configure { dependsOn(syncMraidBridge) }

afterEvaluate {
    publishing {
        publications.create<MavenPublication>("release") {
            from(components["release"])
            artifactId = if (legacyAds) "engage-ads-core-legacy" else "engage-ads-core"
            pom { engagePom("Core transport and rendering runtime") }
        }
        repositories { maven { name = "Staging"; url = uri(rootProject.layout.buildDirectory.dir("staging-repository")) } }
    }
    signing {
        val key = providers.gradleProperty("signingKey").orNull
        if (key != null) { useInMemoryPgpKeys(key, providers.gradleProperty("signingPassword").orNull); sign(publishing.publications) }
    }
}

fun MavenPom.engagePom(componentDescription: String) {
    name.set("Engage Ads SDK")
    description.set(componentDescription)
    url.set("https://github.com/engage-media/engage-ads-sdk")
    val licenseName = providers.gradleProperty("licenseName").orNull
    val licenseUrl = providers.gradleProperty("licenseUrl").orNull
    require((licenseName == null) == (licenseUrl == null)) { "licenseName and licenseUrl must be provided together" }
    require(licenseName == null || licenseName.isNotBlank()) { "licenseName must not be blank" }
    require(licenseUrl == null || licenseUrl.startsWith("https://")) { "licenseUrl must be an HTTPS URL" }
    if (licenseName != null && licenseUrl != null) licenses { license { name.set(licenseName); url.set(licenseUrl) } }
    developers { developer { id.set("engage-media"); name.set("Engage Media") } }
    scm { connection.set("scm:git:https://github.com/engage-media/engage-ads-sdk.git"); developerConnection.set("scm:git:ssh://git@github.com/engage-media/engage-ads-sdk.git"); url.set("https://github.com/engage-media/engage-ads-sdk") }
}
