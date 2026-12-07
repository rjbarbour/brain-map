# TestFlight Setup Checklist (iPhone Browser)

`testflight.yml` uses **Xcode Cloud Managed Distribution Signing** via an App Store Connect API key. You do **not** need a Mac, Keychain Access, or a `.p12` certificate.

---

## 1. Apple Developer Portal (`developer.apple.com/account`)

1. Sign in with your paid Apple Developer Program account.
2. Note your **Team ID** (10-character string shown under **Membership details**).
3. Go to **Certificates, Identifiers & Profiles → Identifiers → + → App IDs → App → Continue**:
   - **Description:** `Brain Map`
   - **Bundle ID (Explicit):** choose a unique reverse-DNS ID (e.g. `com.<yourname>.brainmap`)
   - Tap **Continue → Register**.

---

## 2. App Store Connect (`appstoreconnect.apple.com`)

1. **Create the App record:**
   - Go to **Apps → + → New App**.
   - **Platform:** iOS
   - **Name:** `Brain Map` (or another unique name if taken)
   - **Primary Language:** English
   - **Bundle ID:** select the App ID registered in Step 1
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

Open `https://github.com/rjbarbour/brain-map/settings/secrets/actions` and add these **5 Repository secrets**:

| Secret Name | Value |
| --- | --- |
| `IOS_BUNDLE_ID` | Exact Bundle ID registered in Step 1 (e.g. `com.<yourname>.brainmap`) |
| `APPLE_TEAM_ID` | 10-character Team ID from Step 1 |
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID UUID from Step 2 |
| `APP_STORE_CONNECT_KEY_ID` | 10-character Key ID from Step 2 |
| `APP_STORE_CONNECT_PRIVATE_KEY` | Full contents of `AuthKey_<KEY_ID>.p8` (open in iPhone Files → Select All → Copy; raw PEM text or base64 both work) |

---

## 4. Trigger the First TestFlight Upload

1. Open `https://github.com/rjbarbour/brain-map/actions/workflows/testflight.yml`.
2. Tap **Run workflow → Run workflow** on `main`.
3. Once the workflow succeeds, open **App Store Connect → Apps → Brain Map → TestFlight** (processing typically takes 5–15 minutes), add yourself to an **Internal Testing** group, and install via the **TestFlight** iOS app.
