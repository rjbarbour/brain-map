# TestFlight Setup Checklist (iPhone Browser)

`testflight.yml` runs on GitHub Actions (`macos-26`) using **Apple Cloud Managed Distribution Signing** via an App Store Connect API key so builds can be triggered from mobile without needing a Mac, Keychain Access, or a `.p12` certificate. Xcode Cloud remains optional for later.

- **Display Name:** `Brain Map`
- **Bundle ID:** `ai.digitalmercenaries.brain-map`
- **Minimum OS / Devices:** Universal iOS/iPadOS **26.0+** (**iPhone 17 Pro Max** and **iPad Pro 13-inch** initially; personal Internal Testing)

---

## 1. Apple Developer Portal (`developer.apple.com/account`)

1. Sign in with your paid Apple Developer Program account.
2. Note your **Team ID** (10-character string shown under **Membership details**).
3. Go to **Certificates, Identifiers & Profiles → Identifiers → + → App IDs → App → Continue**:
   - **Description:** `Brain Map`
   - **Bundle ID (Explicit):** `ai.digitalmercenaries.brain-map`
   - Tap **Continue → Register**.

---

## 2. App Store Connect (`appstoreconnect.apple.com`)

1. **Create the App record:**
   - Go to **Apps → + → New App**.
   - **Platform:** iOS
   - **Name:** `Brain Map` (or another unique name if taken)
   - **Primary Language:** English
   - **Bundle ID:** select `ai.digitalmercenaries.brain-map` registered in Step 1
   - **SKU:** e.g. `brain-map-ios`
   - Tap **Create**.
2. **Create an App Store Connect API Key (Admin role required for Cloud Managed Signing):**
   - Go to **Users and Access → Integrations → App Store Connect API** (Team Keys tab).
   - Tap **+ (Generate API Key)**:
     - **Name:** `GitHub Actions TestFlight`
     - **Access:** **Admin** *(required for cloud-managed distribution signing)*
   - Note the **Issuer ID** (UUID at the top of the page) and the new key's **Key ID** (10 characters).
   - Tap **Download** to save `AuthKey_<KEY_ID>.p8` to your iPhone Files app *(you can only download it once)*.

---

## 3. GitHub Repository Secrets

Open `https://github.com/rjbarbour/brain-map/settings/secrets/actions` and add these **4 Repository secrets** (matching `phrase-prism`; the bundle ID `ai.digitalmercenaries.brain-map` is compiled from `ios/project.yml`):

| Secret Name | Value |
| --- | --- |
| `APPLE_TEAM_ID` | 10-character Team ID from Step 1 |
| `ASC_ISSUER_ID` | Issuer ID UUID from Step 2 |
| `ASC_KEY_ID` | 10-character Key ID from Step 2 |
| `ASC_KEY_P8` | Raw PEM contents of `AuthKey_<KEY_ID>.p8` including `-----BEGIN PRIVATE KEY-----` and `-----END PRIVATE KEY-----` lines (not base64-encoded) |

---

## 4. Trigger the First TestFlight Upload

1. Open `https://github.com/rjbarbour/brain-map/actions/workflows/testflight.yml`.
2. Tap **Run workflow → Run workflow** on `main`.
3. Once the workflow succeeds, open **App Store Connect → Apps → Brain Map → TestFlight** (processing typically takes 5–15 minutes), add yourself to an **Internal Testing** group, and install via the **TestFlight** app on your iPhone 17 Pro Max / iPad Pro 13-inch.
