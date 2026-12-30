# SDK v2 release procedure

Android, Vega and the Roku BrightScript preview ship together under `sdk-v<version>`. Swift Package Manager uses independent Apple tags such as `2.0.0`. Keep historical tags unchanged.

## Release Android, Vega and Roku

1. Update `android/build.gradle.kts` and `vega/package.json` to the same version. Update the public install examples, including the fixture tag in the Fire TV guide. Use a stable version or a numbered preview such as `2.0.0-alpha.5`.
2. Complete verification below and merge the reviewed change into `main`. A merge alone leaves published packages unchanged.
3. Tag the reviewed commit on `main` and push the tag. For example, for an alpha, run the following from the reviewed commit.

```sh
version=2.0.0-alpha.5
git tag -a "sdk-v$version" -m "Engage Android, Vega and Roku $version"
git push origin "sdk-v$version"
```

4. Check [Publish SDK packages](https://github.com/engage-media/engage-ads-sdk/actions/workflows/publish-sdk.yml). It tests all three platforms, builds clean consumers, then adds the Maven artifacts, npm package, Roku source file and SHA-256 manifest to the public [sdk-packages branch](https://github.com/engage-media/engage-ads-sdk/tree/sdk-packages). The final verification builds fresh Android apps against the public Maven URL, checks the selected IMA version, OM classes and legacy resources in all four APKs, compares the downloaded Roku adapter with the tagged file and imports the public Vega package. Wait for this check before sharing a version.
5. Link publishers to the [Android instructions](../android/README.md#install-with-gradle), [Vega instructions](../vega/README.md#integration) or [Roku instructions](../roku/README.md#install). Keep placement settings separate and private.

The package branch uses the workflow's built-in GitHub token. A retry for the same tag and commit preserves existing binaries. To retry a transient verification failure, rerun the failed job. If code or artifacts need to change, publish a new version. Check the registry before retrying any external upload.

## Verification

1. Run `npm --prefix shared ci --ignore-scripts`, shared Node tests, `npm --prefix vega test`, `bash scripts/check-roku.sh` and `node scripts/sync-mraid.mjs --check`.
2. Run `scripts/android-gradle.sh testDebugUnitTest assemble` with JDK 17 and Android SDK 35. Repeat with `-PengageLegacy=true`. Stage both builds and run `scripts/check-android-consumer.py` both with and without `--legacy`.
3. Run `swift test --package-path apple/Core`.
4. On a full-Xcode host, build both package products and all sample apps for iOS/tvOS simulators.
5. Run the device matrix and real-server interoperability cases in `docs/VALIDATION.md`. Do not equate fixture tests with a production server integration or MRAID certification.

## Optional registry publication

The GitHub-hosted packages work independently of these registries. Enable each registry only when its prerequisites are complete.

### npm registry

Configure [npm trusted publishing](https://docs.npmjs.com/trusted-publishers/) for `@engage-media/ads-vega`, GitHub repository `engage-media/engage-ads-sdk`, and workflow `publish-sdk.yml`. Ensure the organization can publish the package and the trust relationship is in place before setting repository variable `PUBLISH_NPM=true`. The workflow submits the tested package to npm after public verification. Previews use the `next` tag and stable releases use `latest`.

### Maven Central

Verify ownership of `com.github.engage-media` in the Central portal. Configure the `android-release` environment with signing secrets `MAVEN_SIGNING_KEY` and `MAVEN_SIGNING_PASSWORD`, plus `CENTRAL_TOKEN_USERNAME` and `CENTRAL_TOKEN_PASSWORD`. Set `MAVEN_LICENSE_NAME` and `MAVEN_LICENSE_URL` to the owner's approved license. The Central bundle check rejects unspecified licensing.

The **Stage Android release** workflow builds the signed core, mobile and TV artifacts together, tests clean consumers and creates a reviewable bundle. Its manual upload option leaves publication to the portal. To submit releases automatically after public verification, set repository variable `PUBLISH_CENTRAL=true`. Check the deployment ID in the [Central portal](https://central.sonatype.org/publish/publish-portal-api/) for the final validation and publication result.

## Apple publication

Run the Apple checks, synchronize the bundled MRAID source, and tag the reviewed commit using its Apple semantic version. Xcode consumers add this repository URL and select EngageAdsMobile or EngageAdsTV. Conditional IMA dependencies keep each product tied to its supported OS family.

No binary distribution repository is required. Keep Apple version tags independent of Android tags. Sample apps must use build-supplied endpoints; there is no default production endpoint embedded in the SDK.

## Release gates

Do not declare a production release until native builds, device behavior, real-server notifications, Maven ownership/publishing, and clean-package installation have been verified. Missing credentials, Xcode, or devices are recorded as unverified gates, never as passing checks.

Open Measurement adds the gates in [OPEN_MEASUREMENT.md](OPEN_MEASUREMENT.md). Production claims must distinguish IMA-owned video measurement from Engage's custom HTML/native integration. Custom-renderer support requires Engage's actual namespaced OM artifacts and validation; a test backend or successful parser tests cannot satisfy this gate. Repeat footprint measurements with those artifacts linked and run the applicable IAB compliance process before claiming certification.
