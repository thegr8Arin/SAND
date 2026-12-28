# Publishing a SAND update

The installed app checks `appcast.xml` attached to the latest public GitHub release. Pushing a commit or a tag alone leaves the installed version unchanged. Publish the four files together.

## Prepare a version

1. Increase both `CFBundleShortVersionString` (the release version) and `CFBundleVersion` (a strictly increasing integer) in [Info.plist](../scripts/Info.plist). Commit the version with the changes.
2. On the release Mac, run the following from the repository root. Replace the example sentence with a short description of what changed.

```sh
python3 scripts/test-provider.py
./scripts/package-local.sh
python3 scripts/verify-package.py --release "Describe what changed in this version."
```

The last command checks the embedded Sparkle framework against the pinned dependency, compares the extracted app with the ZIP and signs the ZIP and update feed via macOS Keychain. It creates a fresh `dist/v<version>/` directory. It refuses to replace a previously staged version. Review the files and run `shasum -a 256 -c SHA256SUMS` inside that directory.

## Publish

Push the tested commit and tag it `v<version>`. Create a draft GitHub release for the tag. Attach the versioned macOS package and ZIP, `appcast.xml` and `SHA256SUMS` with their exact filenames. Publish the draft as the latest release once all four uploads have finished. Editing the signed XML or rebuilding the ZIP invalidates the signature.

Check the [live feed](https://github.com/thegr8Arin/SAND/releases/latest/download/appcast.xml) against the staged file. Use **Check for Updates** in a previous updater-enabled build and confirm that the new version opens. If a release has a problem, mark a known good release with a signed feed as latest and ship the correction with a higher build number.

## Signing identity

The official update key is stored in the release Mac’s Keychain under the account matching the bundle identifier. Keep a secure backup. The repository contains only the public key. Losing the signing key can force users to install a new build manually. Never commit a private key, share it in an issue or upload it to a release.

For an independent fork, change the app and installer identity, use your own GitHub release URL and [generate your own Sparkle keys](https://sparkle-project.org/documentation/). Set the public key in `SUPublicEDKey`. Keep the bundle identifier, Keychain signing account and signed feed identifier consistent across versions.
