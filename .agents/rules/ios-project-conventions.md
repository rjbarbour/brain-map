---
trigger: glob
globs: "ios/**"
---

# iOS Project Conventions (`brain-map`)

## Locked Baseline
- **App & Stack:** `Brain Map` — Universal iOS/iPadOS 3D brain anatomy explorer (**SwiftUI** + **RealityKit**).
- **Bundle ID:** `ai.digitalmercenaries.brain-map` (unit tests: `ai.digitalmercenaries.brain-map.tests`).
- **Minimum OS & Devices:** **iOS 26.0**, Universal iPhone + iPad (`TARGETED_DEVICE_FAMILY: "1,2"`), targeting **iPhone 17 Pro Max** and **iPad Pro 13-inch** initially. Personal TestFlight use initially; public App Store distribution deferred.
- **Compliance Declarations:** Keep `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption: NO` in [`ios/project.yml`](../../ios/project.yml) and keep [`ios/BrainMap/PrivacyInfo.xcprivacy`](../../ios/BrainMap/PrivacyInfo.xcprivacy) valid XML plist.

## XcodeGen & Shared Scheme Discipline
- [`ios/project.yml`](../../ios/project.yml) is the **single source of truth** for the Xcode project.
- Keep `ios/BrainMap.xcodeproj/*` ignored with one narrow exception: only the XcodeGen-generated shared scheme [`ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme`](../../ios/BrainMap.xcodeproj/xcshareddata/xcschemes/BrainMap.xcscheme) is committed (for Xcode Cloud discovery).
- **Never hand-edit `BrainMap.xcscheme`** and never commit any other file inside `ios/BrainMap.xcodeproj/`.
- Keep [`ios/ci_scripts/ci_post_clone.sh`](../../ios/ci_scripts/ci_post_clone.sh) executable in Git (mode `100755`), pinned to a SHA-256-verified XcodeGen release (currently `2.49.0`).

## Scheme regeneration
- `ios/ci_scripts/ci_post_clone.sh` downloads a macOS-only XcodeGen binary and **cannot run inside a Linux Remote Agent VM** (which also lacks `swift`, `xcodebuild`, `xcrun`, and `plutil`).
- Adding or editing `.swift` files under existing source folders (`ios/BrainMap/`, `ios/BrainMapTests/`) does **not** alter `BrainMap.xcscheme` and is safe from Linux.
- For target, configuration or scheme changes, [iOS CI](../../.github/workflows/ios-ci.yml) regenerates the scheme on macOS and checks for drift. A passing check on the latest commit is sufficient without a local Mac.
- If CI reports drift, regenerate on an authorised Mac with `(cd ios && bash ci_scripts/ci_post_clone.sh)`, inspect the generated shared scheme, commit the required change and verify CI again. Keep the CI drift check intact. While the required check is missing or failing, hold the affected merge and continue independent work.

## Testing & Verification Split
- **In Linux VM:** Run `git diff --check`, `python3 -c 'import plistlib; plistlib.load(open("ios/BrainMap/PrivacyInfo.xcprivacy","rb"))'`, check `100755` mode on `ios/ci_scripts/ci_post_clone.sh`, and verify `INFOPLIST_KEY_ITSAppUsesNonExemptEncryption: NO` and version-label consistency.
- **On PR (`ios-ci.yml`):** Tier 1 runs pinned XcodeGen, scheme-drift check, and unsigned Release compile (`generic/platform=iOS`, Xcode 26.6). Apply the `run-ui-tests` PR label when Tier 2 Simulator unit tests (`BrainMapTests`) are required.
- Never weaken or delete `BrainMapTests` assertions; ensure any staged atlas loader falls back gracefully when staged binaries are absent in clean CI checkouts.
