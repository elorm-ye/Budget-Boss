# Android in-app updates

Budget Boss checks the official public GitHub Releases endpoint once per 24 hours when the unlocked app is opened. Manual checks are under Settings → App updates. An available version can be downloaded with progress, verified with SHA-256, and opened in Android's interactive installer. No transaction, SMS, wallet, or personal data is sent to GitHub. The app rejects a mismatched signing certificate, package, version code, invalid manifest, excessive download size, and unexpected redirect. No silent installation or automatic uninstallation.

## Permanent signing (required before publishing)
Earlier previews were debug signed with different keys. The existing installed APK cannot be upgraded safely to a different key. Do not uninstall until data has been preserved; CSV/PDF exports are reports, not full restore backups.

Create a permanent release keystore **on a trusted owner-controlled computer**, back it up securely offline, and keep it outside source control. Use Android Studio's Generate Signed Bundle / APK or Android's keytool. In GitHub repository Settings → Secrets and variables → Actions, create these repository secrets:

- ANDROID_SIGNING_KEYSTORE_BASE64 (base64-encoded keystore)
- ANDROID_SIGNING_STORE_PASSWORD
- ANDROID_SIGNING_KEY_ALIAS
- ANDROID_SIGNING_KEY_PASSWORD

Create repository variable ANDROID_SIGNING_CERT_SHA256 containing the lowercase, colon-free 64-hex-digit certificate fingerprint displayed by keytool / apksigner. Never paste the keystore or its passwords in a chat or commit.

PRs use development-signed test APKs only. The workflow refuses to publish until a main build is signed with the pinned permanent certificate, verified and emulator-tested. It publishes update.json alongside the APK and checksum. Subsequent releases must keep the identical signer and strictly increasing Android version code.

## First transition
A fresh install of the first permanent-signed release is necessary only for installations with an incompatible signer. Existing local data must be protected first. A full backup/restore or migration tool is a separate requirement; exported reports do not automatically restore budgets, goals, or settings. Future permanent-signed updates can replace the existing installation without uninstalling.

Android requires the user to allow installation from Budget Boss and confirm the system installer. They can revoke that permission afterwards. Offline features remain available when the update check fails.
