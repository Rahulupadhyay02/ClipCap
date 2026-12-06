# Releasing ClipCap

Releases are built by GitHub Actions (`.github/workflows/release.yml`) whenever a tag like `v1.0.0` is pushed.

## 1. Cut a release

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

## 2. Turn on Sparkle auto-updates (one time)

Sparkle verifies every update with an EdDSA signature. Until you add keys, the updater stays off and users see no update UI.

1. Build once (`swift build`) so SwiftPM downloads Sparkle, then generate a key pair:
   ```bash
   ./.build/artifacts/sparkle/Sparkle/bin/generate_keys
   ```
   This stores the private key in your login Keychain and prints the **public key**.
2. Export the private key for CI:
   ```bash
   ./.build/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle_private_key.txt
   ```
3. In GitHub, go to **Settings › Secrets and variables › Actions** and add:
   - `SPARKLE_PUBLIC_KEY`: the public key from step 1
   - `SPARKLE_PRIVATE_KEY`: the contents of `sparkle_private_key.txt` (then delete the file)

The app's `SUFeedURL` points to `https://github.com/Rahulupadhyay02/ClipCap/releases/latest/download/appcast.xml`, which always resolves to the newest release's appcast.

## 3. Homebrew

Update `Casks/clipcap.rb` with the new `version` and the `sha256` printed by `make-dmg.sh` (also shown in the release job log), then copy it into your tap repository `Rahulupadhyay02/homebrew-tap` under `Casks/`. Users install with:

```bash
brew install --cask Rahulupadhyay02/tap/clipcap
```

Once the project is notable enough (and notarized), you can submit the cask to `homebrew/cask`.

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
