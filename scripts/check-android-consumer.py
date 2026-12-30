#!/usr/bin/env python3
"""Compile fresh Android apps using only the staged Maven facade artifacts."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', default=json.loads((Path(__file__).resolve().parents[1] / 'vega/package.json').read_text())['version'])
    parser.add_argument('--legacy', action='store_true', help='Verify the isolated API 22 artifacts and IMA version')
    parser.add_argument('--repository', help='Use a published HTTPS Maven repository instead of local staging')
    args = parser.parse_args()
    sdk = 22 if args.legacy else 24
    suffix = '-legacy' if args.legacy else ''
    ima = '3.37.0' if args.legacy else '3.40.0'
    root = Path(__file__).resolve().parents[1]
    staging = root / 'android/build/staging-repository'
    if args.repository and not args.repository.startswith('https://'):
        parser.error('An HTTPS repository is required')
    if not args.repository and not staging.exists():
        raise SystemExit('Stage publications before checking consumers')
    if not all(c.isalnum() or c in '.-' for c in args.version):
        raise SystemExit('Invalid version')
    with tempfile.TemporaryDirectory(prefix='engage-consumer-') as temp:
        base = Path(temp)
        for facade in ('mobile', 'tv'):
            project = base / facade
            source = project / 'src/main/kotlin/example/consumer'
            source.mkdir(parents=True)
            (project / 'settings.gradle.kts').write_text('''pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { maven { url = uri(STAGING); content { includeGroup("com.github.engage-media") } }; google(); mavenCentral() } }
rootProject.name = "EngageConsumer"
'''.replace('STAGING', json.dumps(args.repository or staging.as_uri())))
            (project / 'build.gradle.kts').write_text('''plugins {
    id("com.android.application") version "8.7.3"
    kotlin("android") version "2.0.21"
}
android {
    namespace = "example.consumer"
    compileSdk = 35
    defaultConfig { applicationId = "example.consumer"; minSdk = MINIMUM; targetSdk = 35 }
    buildFeatures { buildConfig = true }
    defaultConfig { buildConfigField("String", "ADS_ENDPOINT", "\\\"https://example.invalid/openrtb\\\"") }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }
    kotlinOptions { jvmTarget = "17" }
}
dependencies {
    implementation("com.github.engage-media:engage-ads-FACADE:VERSION")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
}
tasks.register("checkPlayer") {
    doLast {
        val modules = configurations.getByName("debugRuntimeClasspath").resolvedConfiguration.resolvedArtifacts
            .map { it.moduleVersion.id.toString() }.toSet()
        check(modules.filter { it.startsWith("com.google.ads.interactivemedia.v3:interactivemedia:") }
            == listOf("com.google.ads.interactivemedia.v3:interactivemedia:PLAYER"))
        check(modules.filter { it.startsWith("com.github.engage-media:engage-ads-core") }
            == listOf("com.github.engage-media:engage-ads-coreSUFFIX:VERSION"))
    }
}
'''.replace('FACADE', facade + suffix).replace('MINIMUM', str(sdk)).replace('PLAYER', ima)
    .replace('SUFFIX', suffix).replace('VERSION")', args.version + '")'))
            (project / 'gradle.properties').write_text('android.useAndroidX=true\norg.gradle.jvmargs=-Xmx2g\n')
            (project / 'src/main/AndroidManifest.xml').write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application /></manifest>')
            factory = 'EngageMobile' if facade == 'mobile' else 'EngageTv'
            (source / 'Integration.kt').write_text('''package example.consumer
import android.content.Context
import com.engage.ads.*
import com.engage.ads.FACADE.FACTORY
class Integration(context: Context, measurementBackend: OpenMeasurementBackend? = null) {
    val client: EngageClient = FACTORY.create(context, EngageConfiguration(
        endpoint = Endpoint.OpenRTB26(BuildConfig.ADS_ENDPOINT),
        app = AppMetadata("example.consumer", "Consumer"),
        measurementBackend = measurementBackend,
    ))
    fun close() = client.destroy()
}
'''.replace('FACADE', facade).replace('FACTORY', factory))
            subprocess.run([str(root / 'scripts/android-gradle.sh'), '-p', str(project), 'checkPlayer', 'assembleDebug', '--refresh-dependencies', '--console=plain'],
                           check=True, env=os.environ.copy())
            # Check the app installed by a publisher with only the facade dependency.
            # This namespace belongs to the pinned IMA build, not a standalone Engage SDK.
            [apk] = (project / 'build/outputs/apk/debug').glob('*.apk')
            with zipfile.ZipFile(apk) as archive:
                for entry in ("assets/engage/engage-test.mp4", "com/engage/ads/isrgrootx1.pem"):
                    if (entry in archive.namelist()) != args.legacy:
                        raise RuntimeError(f'Unexpected legacy resource selection for {entry} in {facade}{suffix}')
                if not any(b'Lcom/google/ads/interactivemedia/omid/library/adsession/' in archive.read(name)
                           for name in archive.namelist() if name.startswith('classes') and name.endswith('.dex')):
                    raise RuntimeError(f'IMA OM session classes missing from the {facade} APK')
            print(f'PASS: fresh {facade}{suffix} API {sdk} consumer resolved Maven artifacts and packaged IMA OM classes')


if __name__ == '__main__':
    main()
