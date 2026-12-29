# Budget Boss v1.4.0 — Security & Privacy Update

This branch is a candidate for Android 8.0 and later. It starts at `android-1.3.2-preview.26` (`0e2bf92a7362b4ccc04d12f350685efd7d4eab14`), the latest v1.3.2 tag available at audit time. Local version code 27 follows preview 26. CI uses its monotonic run number. No production upgrade is approved by this document.

## Baseline audit

| Observation confirmed by inspection | Potential consequence or remaining uncertainty |
| --- | --- |
| The app opened ordinary SQLite at `budget_boss.db`. It used full SMS text for duplicate checks. Android backup was disabled. | App-private file exposure could reveal financial records. No evidence of an actual disclosure was found. |
| The four-digit PIN used salted PBKDF2 with a legacy SHA-256 upgrade path. Failed attempts and deadlines existed only in the screen state. | Recreating the screen discarded throttling. Installed devices and their clock behavior were not inspected. |
| The parser already allowed specific sender names and excluded common failed and pending messages. | Permissive separator normalization and additional negative wording could admit misleading receipts. Sender IDs cannot authenticate a payment. |
| Foreground and background notifications included amounts or merchants. A vendored catch printed the exception. The window lacked capture protection. | Notifications, task previews or diagnostic messages might disclose private content. No device logs were collected. |
| Both export paths wrote fixed cache names. CSV strings received quoting but no formula guard. | Spreadsheet interpretation depends on the recipient application. Cached files could remain after sharing. |
| Existing update checks covered GitHub URLs, metadata, size, SHA-256, signer, package and increasing version code. Release builds fell back to debug signing. Main builds could publish automatically when the signer gate passed. | A semantic downgrade with a larger code, post-download modification or misconfigured signing identity deserved additional checks. No compromised release was identified. |

## Implementation and limits

### MASVS-STORAGE and MASVS-CRYPTO

- Android uses SQLCipher 4.10.0 through the locked sqlite3 and sqflite FFI adapters. The regular sqflite plugin supplies the existing database directory. Other platforms keep the old backend. No new Android permission, service or network dependency is required at runtime.
- A locally registered Flutter plugin serves both app and SMS engines. A random 32-byte database key is wrapped with a non-exportable Android Keystore AES-256-GCM key. The app writes an atomic private envelope, syncs it and decrypts it again before use. Hardware backing depends on the device. The app must access the database without a PIN prompt for offline SMS ingestion. PIN locking protects the interface. A compromised running process can access decrypted data.
- Migration runs off the UI thread under a separate SQLite writer lock. It checks integrity and schema versions 1–4, switches the source to rollback journaling, exports to an adjacent staging file, preserves user_version, compares every app table in both directions and reopens the encrypted copy read-only. Integrity, cipher integrity, header and sidecar checks precede same-directory replacement. Older schemas then use the existing upgrade callbacks. No app preferences are cleared. Unknown versions, missing keys on encrypted files and failed checks have no plaintext fallback or destructive reset.
- Keep the app installed on error. Free space for a full copy and retry. Interrupted staging is discarded only while the original plaintext database exists. Once converted, v1.3.2 cannot read the encrypted database. Recovery requires a compatible forward update and the original key. Never force a downgrade. Filesystem deletion does not guarantee forensic erasure of earlier plaintext blocks.
- Receipt attachments, preferences and shared files are outside SQLCipher. Large migrations need temporary disk space and memory for integrity checks. Test representative histories before rollout. Benchmarking and actual device key-loss handling remain open.

### MASVS-AUTH and MASVS-PLATFORM

New PINs have six digits. Existing four-digit v2 and legacy PINs remain usable. Salted PBKDF2-HMAC-SHA256 stays at 120,000 iterations. Android commits the non-secret failure count and deadline to private preferences on a worker before PIN verification. Failures 5 onward wait 30, 60, 120, 240, 480 and at most 900 seconds. Successful PIN verification clears the throttle. Biometrics remain an independent unlock option. Manual clock changes can affect deadlines.

Exports, destructive financial actions, SMS source changes and historical re-import, biometric changes, disabling capture protection and APK installation request fresh authentication. PIN removal retains its existing challenge. Where no app lock is configured, Android device authentication is requested. Users with no device credential need to set an app PIN to use protected actions. Setting up a first PIN does not prove prior ownership.

Screen protection defaults on and can be changed in Settings. Pausing sets FLAG_SECURE even when capture is allowed in the foreground. Android 13 and newer also disable task screenshots directly. Older OEM recents behavior needs testing. Notifications use secret visibility and generic transaction text. Release framework and asynchronous errors use fixed diagnostics. The SMS handler no longer prints exception values. Third-party and OS logging still require logcat review.

### MASVS-PRIVACY and MASVS-CODE

SMS validation recognizes known provider names and aliases, rejects arbitrary separator insertion, suspicious control characters, links, multiple transaction amounts, additional OTP, failure and pending wording, and bodies over 4,096 characters. Existing Telecel request handling may store an explicitly reported balance only. It does not infer spending. New or updated rows use SHA-256 fingerprints in the existing rawSms column. Existing bodies stay inside the encrypted database until edited. Duplicate checks compare either form within the existing two-minute provider and subscription window. Distinct known SIMs remain independent. Similar legitimate messages may be suppressed and reworded or delayed duplicates may pass. Review wallets when carriers change formats.

CSV strings with spreadsheet operators, including common whitespace and Unicode variants, receive a leading apostrophe. Numeric amounts remain numeric. Shared files use UUIDs in private cache. Android removes the source after the chooser returns. The plugin copy is eligible for cleanup after 15 minutes to allow reading. A timer, startup and later exports sweep only matching old files, including legacy names. If the process stops, cleanup may wait until a later launch. Recipients control their own copies.

### MASVS-NETWORK and release integrity

The updater retains HTTPS host restrictions, SHA-256 and single-signer enforcement. It rejects lower semantic versions even with larger build numbers and rechecks the installed version, signer, file length and hash before installation. Android checks the archive version name, build, debuggable flag, package, private path and signer before handing off to the system installer. The signing key is the trust anchor. A compromised permanent key or compromised device is outside these guarantees.

A production build requires permanent credentials. Local development signing requires explicit `BUDGET_BOSS_TEST_APK=1`. Publication requires a manual workflow dispatch on main with publish selected, all credentials, a matching pinned certificate, a non-debug certificate and manifest, successful preview checks and a monotonic build. Keep the approval input off during testing. Provision secrets only after review. Use protected branches and restrict who can change release workflows. No GitHub settings or repository secrets were changed.

Dependabot covers Pub, Gradle, npm and Actions. Security CI adds redacted Gitleaks, npm audit, OSV and CodeQL checks. CodeQL buildless Java analysis does not cover Kotlin or Dart. Review native code separately. CI availability, scheduled execution and workflow permissions still require verification. MASVS references describe the controls targeted, without implying certification.

## Verification record

Tests used fictional data and a clean checkout. The build environment used Flutter 3.41.9 and Linux x64. Results apply to this branch only.

| Check | Result and scope |
| --- | --- |
| Flutter analysis | `flutter analyze --no-pub --no-fatal-infos --no-fatal-warnings` completed with 224 informational findings, including 188 under vendor. No warnings or errors. |
| Flutter suite | 58 passed with SQLCipher loaded on Linux. Includes original UI, v1 schema upgrade, SMS inbox and live decoding, known and unknown SIMs, wallet balances, budgets, historical refresh, four-digit compatibility, six-digit PINs, progressive throttle, export, privacy and update checks. Throttle persistence was simulated by reloading stored state. |
| SQLCipher | Used upstream 4.10.0 at `d41a25f448ba08ce24c0a599cf322046bdaa135a`. Verified actual v4 schema row equality across five tables, interrupted staging, retry, wrong-key rejection, no plaintext sample in the copy and refusal of future schema. The initial staging open failed because the source used read-write without create. Explicit staging creation resolved that failure. |
| Authentication test correction | Initial elapsed-time assertion could truncate a fractional millisecond to 59 seconds. Retested using integer epoch milliseconds and a 60,000 ms minimum. |
| JVM | Both existing SmsSubscriptionIdTest cases passed with the standalone Kotlin compiler and JUnit 4.13.2. These cover native ID normalization only. |
| APK and metadata | Four Python signer-parser tests passed including debug identity rejection. Flutter tests covered malformed metadata, GitHub host restrictions, signer mismatch, lower versions, replay and same-length modification. |
| Repository scans | Gitleaks 8.24.3 found no matches across 42 baseline commits and a subsequent 45-commit scan. npm audit found zero advisories in a fresh temporary resolution of 170 dependencies with scripts disabled. The web app has no committed lockfile. The OSV Pub snapshot contained 14 advisories. Four entries referenced packages in pubspec.lock and none included the locked versions in their affected ranges. Native dependency coverage remains incomplete. Scans cannot establish absence of secrets or vulnerabilities. |
| Workflows | actionlint 1.7.9 passed with ShellCheck disabled after removing the unsupported pub-cache input. Python smoke script syntax checked. No remote workflow outcome assumed. |

To repeat the SQLCipher run, use the pinned build steps in `.github/workflows/android.yml` and set `TEST_SQLCIPHER=1` and `LD_LIBRARY_PATH` to the directory containing the resulting libsqlite3.so for the entire Flutter test command. Standard SQLite alone skips the two encrypted migration tests. Run the Python tests from budget_boss with `python3 -m unittest discover -s tool -p 'test_apk_signer_certificate.py'`.

## Before release approval

1. On disposable Android 8 and modern devices, populate signed v1.3.2 with synthetic transactions, wallet overrides, both SIMs, budgets, savings goals and preferences. Upgrade in place using the same signer. Compare rows, reported balances, PIN and preferences. Check offline cold launch, concurrent background SMS, force-stop, reboot, low disk and terminated migration. Repeat on 16 KB page sizes where available. Verify a wrong key produces a recoverable error without creating a new wallet.
2. Check four- and six-digit PINs, biometric cancellation, failed attempts across process death, and every sensitive action. Inspect lock-screen notifications, recent apps, logcat, screenshots, recording and both sharing formats with delayed receivers.
3. Verify a genuine update through Android's installer. Check unsigned, altered, differently signed and older APKs are refused. Confirm production certificate continuity and review the release workflow before authorizing manual dispatch.
4. Confirm the security workflow runs, review dependency alerts and measure startup, migration time, peak memory and long-history import on physical devices. No Android hardware, emulator, production key or real user data was used in these local tests.

## Release-gate handoff

The Android preview and security workflows passed on candidate commit `cc547ae12dfb3c7e04681d92fd545b08be5789cc`. The empty-database Android check did not establish that a populated signed installation survives migration. The subsequent release gate creates an expense, a budget and a savings goal with a contribution through the app UI using fictional data, verifies their amounts and identities, then repeats verification after process death. For an explicitly approved signed main dispatch it creates the data in the exact latest signed APK first and verifies the same records after `adb install -r`. Both Android API 26 and 34 emulator jobs are required before publication. The SQLCipher row-comparison suite independently tests all five wallet tables, including reported balances. No real customer data or credentials are used in these tests. The physical-device, long-history, low-storage and device-key-loss tests listed above remain limitations until actually completed.

Do not install an older version over an encrypted database. Do not uninstall or clear data to resolve a migration issue. For a failed upgrade maintain the existing data and issue a compatible forward fix.
