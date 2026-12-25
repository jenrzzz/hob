# Plan: every push to main lands on every device

Goal: a push to `main` that touches `clients/ios/` archives the app on a
GitHub-hosted Mac, uploads it to App Store Connect, and TestFlight installs it
on every phone, iPad and Apple-silicon Mac in the household, with no taps.

Status: the repo's part is written (`.github/workflows/ios.yml`,
`clients/ios/ExportOptions.plist`, `project.yml`); the Apple and GitHub setup
below is still to do, and the first run is untested.

## Shape

```
push to main (clients/ios/**)
  └─ .github/workflows/ios.yml on xcode-27   (free: the repo is public)
       xcodegen generate
       import signing certs into a throwaway keychain
       xcodebuild archive        (automatic signing, App Store Connect API key)
       xcodebuild -exportArchive (ExportOptions: app-store-connect, destination upload)
  └─ App Store Connect processes the build (5–15 min)
  └─ internal TestFlight group "Household", automatic distribution
  └─ TestFlight on each device, Automatic Updates on
```

Why TestFlight rather than ad hoc: ad hoc builds need every device's UDID
registered and a tap to install each build. TestFlight internal testing has no
review, reaches up to 100 people on the team, and installs updates on its own.

## Your part (Apple and GitHub, about an hour)

1. **App IDs.** In the developer portal, check that `place.amber.hob` and
   `place.amber.hob.share` are explicit App IDs, with Push Notifications and
   HealthKit (and its Background Delivery) on the app's. Turning on a
   capability invalidates the *Hob App Store* profile: remake it under the same
   name, or the export fails. Xcode's automatic signing has probably made both already, from
   running on the phone.
2. **App record.** App Store Connect → Apps → + → New App: iOS, bundle ID
   `place.amber.hob`, any SKU. The *store* name must be unique across the App
   Store, so "Hob" may be taken: anything works ("Hob Companion"), since the
   name on the home screen stays `CFBundleDisplayName`, Hob.
3. **API key.** Users and Access → Integrations → App Store Connect API → Team
   Keys → +. CI uses it to fetch provisioning profiles and upload, so it needs
   access to Certificates, Identifiers & Profiles: App Manager if the key can
   be given that, otherwise Admin. Download the `.p8` (only once) and note the
   key ID and the issuer ID.
4. **Certificates.** On the Mac, in Keychain Access → My Certificates, select
   your *Apple Development* and *Apple Distribution* identities (make the
   distribution one in Xcode → Settings → Accounts → Manage Certificates if you
   have none) and export both as one `.p12`, with a password. Archiving signs
   for development and exporting re-signs for distribution; handing CI both
   keeps `-allowProvisioningUpdates` from minting a new certificate each run.
5. **Secrets** on `jenrzzz/hob` (Settings → Secrets and variables → Actions),
   or with `gh`:
   ```sh
   gh secret set ASC_KEY_P8        < AuthKey_XXXXXXXXXX.p8
   gh secret set ASC_KEY_ID        --body XXXXXXXXXX
   gh secret set ASC_ISSUER_ID     --body xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
   base64 -i signing.p12 | gh secret set SIGNING_P12_BASE64
   gh secret set SIGNING_P12_PASSWORD
   gh secret set APPLE_TEAM_ID     --body XXXXXXXXXX
   gh secret set HOB_SERVER_URL    --body https://hob.…
   ```
   `HOB_SERVER_URL` is a secret, not a variable, so the household's host stays
   out of the public repo's logs.
6. **TestFlight group.** In the app → TestFlight → Internal Testing → + : a
   group ("Household") with automatic distribution on, so each processed build
   goes to it unasked. Add yourself and anyone else; each needs an App Store
   Connect user on the team with access to the app.
7. **Devices.** On every phone, iPad and Mac: install TestFlight, sign in with
   the tester's Apple ID, accept the invite, and turn on Automatic Updates for
   Hob.

## The repo's part (Claude writes it, you review)

- `project.yml`: `ITSAppUsesNonExemptEncryption: false` in Hob's Info.plist.
  Without it every build waits in App Store Connect on the export-compliance
  question. Hob uses only HTTPS, which is exempt.
- `clients/ios/ExportOptions.plist`: `method: app-store-connect`,
  `destination: upload`, `signingStyle: manual`, `uploadSymbols: true`.
  It names the App Store profiles *Hob App Store* and *Hob Share App Store*,
  which `bin/fetch-profiles` installs with the API key. Automatic signing would use
  Apple's cloud signing, which needs an Admin key. Both profiles are tied to the
  distribution certificate and expire with it (December 2027): replacing the
  certificate, or changing an App ID's capabilities, means remaking them in
  the portal under the same names.
  The team ID is put in at run time with `plutil`.
- `.github/workflows/ios.yml`:
  - `on: push` to `main` with `paths: [clients/ios/**, .github/workflows/ios.yml]`,
    plus `workflow_dispatch`. Never `pull_request`, so signing secrets stay out
    of fork PRs.
  - `concurrency: ios-testflight`, not cancelling one in flight: half an upload
    is worse than a queued one.
  - `runs-on: xcode-27`; `brew install xcodegen`.
  - Build number `${{ github.run_number }}.${{ github.run_attempt }}` as
    `CURRENT_PROJECT_VERSION` on the xcodebuild line (it reaches both targets,
    which must match). App Store Connect refuses a number it has seen, and a
    re-run gets a new attempt.
  - `DEVELOPMENT_TEAM`, `HOB_SERVER_URL` and the API key
    (`-authenticationKeyPath/-ID/-IssuerID`, `-allowProvisioningUpdates`) on
    the archive and export lines; the keychain is deleted at the end.
- Later, optional: upload dSYMs to Sentry; a simulator build in `ci.yml` on
  pull requests that touch `clients/ios/`, so a broken build is caught before
  main.

## If signing fails

The archive signs automatically, for development; the export re-signs by hand
with the distribution certificate and the two App Store profiles. "No profiles
for 'place.amber.hob' were found" at export means a profile is missing,
invalid or renamed: check both in the portal against `ExportOptions.plist`.

## After the first build

- Opening the TestFlight build replaces the Xcode-installed one (same bundle
  ID). The key lives in the team's keychain group, so it should survive; if
  not, sign in again.
- The app now reports a **production** push token (no embedded profile, see
  `PushEnvironment.swift`) and re-registers on launch. hob's APNs key serves
  both hosts, so nothing changes server-side. Check with Settings → *Send a
  test notification*.
- Builds expire after 90 days. Pushing more often than that keeps them fresh.
