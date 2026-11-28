# Releasing to TestFlight

`.github/workflows/testflight.yml` archives the app and uploads it to App Store Connect, where it appears in TestFlight. It needs one-time setup by someone with an Apple Developer account. CI can't do this part.

## One-time setup

1. **Pick the bundle ID.** The repository uses `org.example.multica-ios` as a placeholder. In [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list), register:
   - the app ID, e.g. `com.example.multica`, with the **App Groups** capability
   - the widget ID, `com.example.multica.widgets`, also with **App Groups**
   - the app group `group.com.example.multica`

   Automatic signing can also create these on the first archive, if the API key has the **Admin** role.
2. **Create the app** in [App Store Connect](https://appstoreconnect.apple.com/apps) with that bundle ID.
3. **Create an API key.** Go to Users and Access › Integrations › App Store Connect API › Team Keys and generate a key with the **App Manager** role (**Admin** if automatic signing should register IDs). Download the `.p8` file; it can only be downloaded once.
4. **Add repository settings** under Settings › Secrets and variables › Actions:

   | Kind | Name | Value |
   | --- | --- | --- |
   | Secret | `APP_STORE_CONNECT_KEY_ID` | the key's ID |
   | Secret | `APP_STORE_CONNECT_ISSUER_ID` | the issuer ID shown above the keys list |
   | Secret | `APP_STORE_CONNECT_PRIVATE_KEY` | the full contents of `AuthKey_<id>.p8` |
   | Variable | `APPLE_TEAM_ID` | the 10-character team ID |
   | Variable | `BUNDLE_ID` | the app's bundle ID, e.g. `com.example.multica` |

## Uploading a build

- **Tag a version:** `git tag v0.2.0 && git push origin v0.2.0`. The tag sets the marketing version.
- **Or run it by hand:** Actions › TestFlight › Run workflow. This keeps the version in `App/project.yml`.

The build number is the workflow's run number, so it always increases. Signing uses cloud-managed certificates through the API key, so no certificate or profile is stored in the repository. When the upload finishes, App Store Connect processes the build for a few minutes before it appears in TestFlight. Add internal testers there once.

If something is missing, the first step fails and names the missing setting. Archive and export logs are attached to failed runs.

## Universal links and push

These need the same team ID and bundle ID; see [PLATFORM.md](PLATFORM.md):

- **Universal links** need the server to publish `apple-app-site-association`, and the associated-domains entitlement.
- **Remote push** needs a device-token API on the server first.
