# Releasing to TestFlight

`.github/workflows/testflight.yml` archives the app and uploads it to App Store Connect, where it appears in TestFlight. It signs with the App Store Connect key stored in the `prod` environment.

## One-time setup

1. **Identifiers.** The app's bundle ID is `com.vpetersson.multica` (`APP_BUNDLE_ID` in `App/project.yml`, or override it with a repository variable `BUNDLE_ID`). It needs:
   - the app ID `com.vpetersson.multica`, with the **App Groups** capability
   - the widget ID `com.vpetersson.multica.widgets`, also with **App Groups**
   - the app group `group.com.vpetersson.multica`

   Register them in [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list). Automatic signing can also create them on the first archive, if the API key has the **Admin** role.
2. **Create the app** in [App Store Connect](https://appstoreconnect.apple.com/apps) with that bundle ID.
3. **Secrets.** They live in the repository's **`prod` environment**: `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` (the `.p8` file, base64-encoded) and `APPLE_TEAM_ID`. The key needs at least the **App Manager** role. Only jobs that declare `environment: prod` can read these secrets, and each run waits for the environment's reviewer to approve it.

Without the secrets, for example on a fork, the job prints a notice and skips the signing steps.

## Uploading a build

- **Tag a version:** `git tag v0.2.0 && git push origin v0.2.0`. The tag sets the marketing version.
- **Or run it by hand:** Actions › TestFlight › Run workflow. This keeps the version in `App/project.yml`.

The build number is the workflow's run number, so it always increases. Signing uses cloud-managed certificates through the API key, so no certificate or profile is stored in the repository. When the upload finishes, App Store Connect processes the build for a few minutes before it appears in TestFlight. Add internal testers there once.

If a secret is missing, the run skips the upload with a notice that names it. Archive and export logs are attached to failed runs.

## Universal links and push

These need the same team ID and bundle ID; see [PLATFORM.md](PLATFORM.md):

- **Universal links** need the server to publish `apple-app-site-association`, and the associated-domains entitlement.
- **Remote push** needs a device-token API on the server first.
