# Release

Nothing here needs a Mac. Uploads are manual and stay off until `TESTFLIGHT_ENABLED` is `true`.

## First time

1. In App Store Connect, open **Users and Access → Integrations** and create an API key with the **App Manager** role. Download the `.p8` (only possible once) and note the Key ID and Issuer ID. The Team ID is at <https://developer.apple.com/account>, under Membership.
2. Run `scripts/setup_signing.sh csr` and follow the steps it prints to create the distribution certificate.
3. Run `scripts/setup_signing.sh secrets CERT.cer AuthKey_XXXX.p8`. It stores everything in GitHub Secrets.
4. `gh variable set TESTFLIGHT_ENABLED --body true`
5. `gh workflow run testflight.yml -f lane=register` registers both bundle ids with HealthKit.
6. In App Store Connect, create the app with the bundle id `dev.rodrigonava.lift`. The name must be unique in the store; this one is registered as "Lift: Contador de Reps".
7. In the app's TestFlight tab, create an internal group with automatic distribution. Internal testers must be users of the App Store Connect team.

## Every upload

`gh workflow run testflight.yml --ref next -f lane=beta` (or `--ref main`), then install from the TestFlight app. The build number is the workflow run number.

## Public release checklist

- [ ] Accuracy measured on real recordings, per exercise
- [ ] Every screen tried on a real iPhone and Apple Watch, in Portuguese and English
- [ ] Privacy policy URL: `https://github.com/rohnavarro/lift/blob/main/PRIVACY.md`, up to date with what the app does
- [ ] App Privacy answers in App Store Connect ("Data Not Collected", if still true)
- [ ] `NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription` and `NSMotionUsageDescription` describe the actual use
- [ ] Description mentions the Apple Health integration and makes no medical claims
- [ ] Screenshots for iPhone and Apple Watch, in both languages
- [ ] Support URL: `https://github.com/rohnavarro/lift/issues`
- [ ] Review notes: how to try the app without a gym, and that Hevy is optional
- [ ] External TestFlight group with a public link (needs Beta App Review)
