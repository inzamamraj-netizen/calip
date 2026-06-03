# Sparkle (auto-updates)

Calip ships with a Sparkle stub ready to be wired up. To
enable auto-updates:

## 1. Add Sparkle as a SwiftPM dependency

Edit `project.yml` and add to `packages:` (top-level):

```yaml
packages:
  Sparkle:
    url: https://github.com/sparkle-project/Sparkle
    from: "2.6.4"
```

Then in the `Calip` target add:

```yaml
    dependencies:
      - package: Sparkle
        product: Sparkle
```

Re-run `xcodegen generate`.

## 2. Add Sparkle keys to Info.plist

```xml
<key>SUFeedURL</key>
<string>https://YOUR-DOMAIN/appcast.xml</string>
<key>SUPublicEDKey</key>
<string>YOUR-SPARKLE-PUBLIC-KEY</string>
<key>SUEnableAutomaticChecks</key>
<true/>
```

## 3. Bootstrap Sparkle in AppDelegate

```swift
import Sparkle

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var updater: SPUUpdater?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // ... existing setup ...
        let updater = SPUUpdater(
            hostBundle: Bundle.main,
            applicationBundle: Bundle.main,
            userDriver: SPUStandardUserDriver(hostBundle: Bundle.main, delegate: nil),
            delegate: nil
        )
        updater.start()
        self.updater = updater
    }
}
```

## 4. Generate an appcast

Build a release, sign + notarize it, then run `generate_appcast` from the
Sparkle distribution to produce `appcast.xml`. Host it on
https/https-reachable static storage (GitHub Pages, S3, etc.).

## 5. Sign the app

Final release builds must be signed with your Developer ID and
notarized:

```bash
codesign --deep --force --options runtime --sign "Developer ID Application: Your Name (TEAMID)" Calip.app
xcrun notarytool submit Calip.zip --keychain-profile "your-profile" --wait
xcrun stapler staple Calip.app
```

The `scripts/sign_and_notarize.sh` helper automates this once you've
configured your keychain profile with `xcrun notarytool store-credentials`.
