# Releasing ClipCap

Releases are built by GitHub Actions (`.github/workflows/release.yml`) whenever a tag like `v1.0.0` is pushed.

## 1. Cut a release

Optionally write `docs/release-notes/v1.0.0.md` first. It's published at the top of the GitHub Release.

```bash
echo "1.0.0" > VERSION
git commit -am "Release 1.0.0"
git tag v1.0.0
git push origin main --tags
```

The workflow:
1. Runs `swift test`.
2. Builds a Universal (arm64 + x86_64) `ClipCap.app` with `scripts/build-app.sh`.
3. Packages `ClipCap-1.0.0.dmg` with `scripts/make-dmg.sh`.
4. If Sparkle keys are configured, signs the DMG and generates `appcast.xml`.
5. Publishes a GitHub Release with the DMG (and `appcast.xml`).

## 2. Sparkle auto-updates

Sparkle verifies every update with an EdDSA signature.

- The **public key** is committed in `Resources/Info.plist` (`SUPublicEDKey`). It isn't secret.
- The **private key** lives in your login Keychain and in the GitHub secret `SPARKLE_PRIVATE_KEY`. Never commit it.

The release workflow signs each DMG and publishes `appcast.xml` with the release. The app's `SUFeedURL` points to `https://github.com/Rahulupadhyay02/ClipCap/releases/latest/download/appcast.xml`, which always resolves to the newest release.

To set this up on a new machine or rotate keys:
```bash
./.build/artifacts/sparkle/Sparkle/bin/generate_keys        # creates/prints the public key
./.build/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle_private_key.txt
```
Put the file's contents into the `SPARKLE_PRIVATE_KEY` secret, then delete the file.

> Rotating the key breaks updates for existing installs. Keep a backup of the private key (e.g. in your password manager).

## 3. Homebrew

The tap lives in `Rahulupadhyay02/homebrew-tap` (`Casks/clipcap.rb`). Users install with:

```bash
brew install --cask Rahulupadhyay02/tap/clipcap
```

**Automatic updates (recommended):** create a fine-grained personal access token with *Contents: Read and write* access to `homebrew-tap` only, and save it as the `HOMEBREW_TAP_TOKEN` secret in the ClipCap repo. Each release then updates the cask's version and checksum by itself.

**Manually:** copy `Casks/clipcap.rb` into the tap, and set `version` and `sha256` from the release's `SHA256.txt`.

## 4. Code signing and notarization (when you have an Apple Developer ID)

Add these repository secrets, and the release workflow will sign with your Developer ID and notarize automatically:

| Secret | Value |
|---|---|
| `MACOS_CERTIFICATE_P12` | Base64 of your *Developer ID Application* certificate (`base64 -i cert.p12`) |
| `MACOS_CERTIFICATE_PASSWORD` | Its export password |
| `MACOS_SIGNING_IDENTITY` | e.g. `Developer ID Application: Rahul Kumar (TEAMID)` |
| `NOTARY_APPLE_ID` | Your Apple ID email |
| `NOTARY_TEAM_ID` | Your Team ID |
| `NOTARY_PASSWORD` | An app-specific password |

Until then, releases are ad-hoc signed and the README explains how to open an unnotarized app.
