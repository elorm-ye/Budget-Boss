<div align="center">

<img src="docs/material-3/banner.svg" alt="Budget Boss — Your money, your rules" width="100%">

# Budget Boss

**Personal finance for Ghanaian Mobile Money users.**

Track MoMo transactions and custom accounts, reconcile transfers, plan recurring bills, set budgets and work towards savings goals in Ghana cedis (GH₵).

[![Download Android APK](https://img.shields.io/badge/DOWNLOAD_ANDROID_APK-1559D6?style=for-the-badge&logo=android&logoColor=white)](https://github.com/elorm-ye/Budget-Boss/releases/latest/download/budget-boss.apk)

[Release notes](https://github.com/elorm-ye/Budget-Boss/releases/latest) · [Download source ZIP](https://github.com/elorm-ye/Budget-Boss/archive/refs/heads/main.zip)

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-3.11%2B-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
![Android](https://img.shields.io/badge/Android-8.0%2B-3DDC84?logo=android&logoColor=111111)
![SQLite](https://img.shields.io/badge/SQLite-Local_storage-003B57?logo=sqlite&logoColor=white)

[Features](#features) · [Screenshots](#screenshots) · [Getting started](#getting-started) · [Privacy](#privacy-and-permissions)

</div>

## Overview

Budget Boss is an Android-first finance tracker built around the Ghanaian Mobile Money ecosystem. With SMS permission, it can parse recognised MoMo notifications and record transactions. Choose all SIMs or a particular SIM for new imports and live tracking. You can also add transactions manually, plan spending by category, track savings goals and review spending insights in one place.

## Screenshots

<table>
  <tr>
    <td width="33%"><img src="docs/material-3/screenshots/dashboard.jpg" alt="Budget Boss dashboard with balance, income, expenses, quick actions and budgets" width="100%"></td>
    <td width="33%"><img src="docs/material-3/screenshots/transactions.jpg" alt="Transactions and search filters" width="100%"></td>
    <td width="33%"><img src="docs/material-3/screenshots/budgets.jpg" alt="Category budget cards with spending progress" width="100%"></td>
  </tr>
  <tr>
    <td align="center"><b>Dashboard</b></td>
    <td align="center"><b>Transactions</b></td>
    <td align="center"><b>Budgets</b></td>
  </tr>
</table>

<table>
  <tr>
    <td width="50%"><img src="docs/material-3/screenshots/goals.jpg" alt="Savings goals with progress bars and target amounts" width="100%"></td>
    <td width="50%"><img src="docs/material-3/screenshots/analytics.jpg" alt="Analytics showing cash flow and spending by category chart" width="100%"></td>
  </tr>
  <tr>
    <td align="center"><b>Savings goals</b></td>
    <td align="center"><b>Analytics</b></td>
  </tr>
</table>

[View the dashboard in dark mode](docs/material-3/screenshots/dashboard-dark.jpg)

<sub>Real Flutter screens captured at mobile size with fictional demonstration transactions, budgets and goals. No private SMS or financial data was used.</sub>

## Features

| Feature | What it does |
| --- | --- |
| **MoMo tracking** | Import historical messages and listen for new SMS from recognised MTN MoMo, Vodafone/VodaCash/Telecel Cash and AirtelTigo/AT Money sender IDs. |
| **Separate wallets** | Switch between All Wallets and each MTN, Telecel or AT SIM profile on Home, Activity and Analytics. Reported balances are SMS snapshots; unknown SIM and cash are excluded from combined balances. Manual entries can be assigned to a wallet; budgets and goals remain global. |
| **Custom accounts** | Add cash, bank, debt or business accounts, set opening balances, assign manual records, and archive accounts without deleting history. Custom account balances are ledger estimates, distinct from provider-reported MoMo snapshots. |
| **Reconciliation** | Review proposed transfers between owned accounts, confirm linked records, classify fees and reconcile refunds or reversals. Internal transfers and pending items are not income or spending; explicitly itemised receipt fees remain expenses. |
| **Recurring payments** | Plan bills, subscriptions and regular income; see due and upcoming occurrences and confirm actual payments or match an existing transaction without counting the same payment twice. |
| **SIM selection** | On dual-SIM phones, choose a specific active SIM or all SIMs. The app uses Android subscription IDs, never assumes the carrier name identifies a SIM. |
| **Dashboard** | Review the latest recorded balance, monthly income and expenses, budgets and recent transactions. |
| **Transaction history** | Add manual entries, automatically categorise recognised messages, and search or filter records. |
| **Budgets** | Set weekly or monthly category limits and monitor spending progress. |
| **Savings goals** | Choose a target amount, contribute manually and track progress towards a deadline. |
| **Analytics** | Review net cash flow, category spending, top merchants, month-to-month comparisons, savings rate, estimated month-end spending and budget pacing. |
| **Preferences** | Light/dark themes, notification settings, PIN and biometric lock options. |
| **Export** | Share transactions as CSV or PDF. |

MoMo parsing is rule-based and may not recognise every provider message format. Verify imported amounts and categories against your actual Mobile Money records.

## Getting started

### Install on Android

1. Tap **[Download Android APK](https://github.com/elorm-ye/Budget-Boss/releases/latest/download/budget-boss.apk)** on an Android 8.0+ phone.
2. Open the downloaded APK. If Android asks, allow installation from your browser or file manager for this download.
3. Open Budget Boss. Choose SMS import for recognised Mobile Money messages, select your preferred SIM or all SIMs, or skip it and enter transactions manually. Change the selection later in **Settings → SMS source**, or when using **Re-import SMS**. The import summary reports how many SMS Android returned, recognised MoMo messages and new transactions. Telecel Cash receipts from T-CASH are supported; requests awaiting confirmation are not counted as completed payments.

Official current builds use the permanent Budget Boss signing certificate. Each release’s SHA-256 checksum is available [here](https://github.com/elorm-ye/Budget-Boss/releases/latest/download/budget-boss.apk.sha256). Automated regression tests and Android emulator installation/onboarding/navigation checks are part of the release workflow. Actual carrier SMS formats, physical dual-SIM devices and biometric hardware still require testing on real devices.

**Already installed a permanently signed official build?** Open Settings → App updates or install the official newer APK without uninstalling. If you still have an earlier development-signed preview, do not uninstall to resolve a signer mismatch without protecting your records first; exports are not a complete editable database backup.

### Build from source

The repository contains the Flutter application in `budget_boss/`. The root React/Vite files are not the mobile finance app.

Requirements: [Flutter](https://docs.flutter.dev/get-started/install) **3.41.9 or compatible newer version** (Dart 3.11.5+), Android SDK, JDK 17 and an Android 8.0+ device/emulator.

```bash
git clone https://github.com/elorm-ye/Budget-Boss.git
cd Budget-Boss/budget_boss
flutter pub get
flutter run
```

Build an Android APK locally:

```bash
flutter build apk --release
```

The resulting application is normally located at `build/app/outputs/flutter-apk/app-release.apk`. Public GitHub builds use permanent signing through the approved release workflow. Local release builds require the project’s signing configuration or the explicit test-build mode; do not distribute test-signed APKs as official updates.

> The project currently has Android platform files only. An iOS build is not available. The source ZIP is for developers; the Android APK above is the installer.

## Privacy and permissions

Budget Boss uses a local SQLite database and does not require a bank login or Mobile Money PIN. It asks for Android SMS access to import and classify applicable messages. SMS permissions can be declined if you prefer manual entry. Identifying a particular SIM requires optional phone-state permission; the app does not read phone numbers or contacts. Unidentified messages are skipped when a specific SIM is selected. Previously recorded transactions remain unchanged. Android automatic backup is disabled to protect local financial data. Treat downloaded builds and exports as sensitive: finance records and message text can contain personal information. Only grant permissions to a version you trust, and review records before relying on its calculations.

## Tech stack

| Layer | Implementation |
| --- | --- |
| User interface | Flutter, Dart, Material 3, Outfit typography |
| State | Provider |
| Storage | sqflite (SQLite), SharedPreferences |
| Mobile Money | another_telephony and rule-based SMS parser |
| Charts | fl_chart |
| Security | local_auth, flutter_secure_storage |
| Notifications | flutter_local_notifications |
| Exports | CSV, PDF, share_plus |

## Project structure

```text
budget_boss/
  lib/
    core/          App constants, categories, theme
    models/        Transaction, budget, category, savings goal
    providers/     State and dashboard orchestration
    screens/       Dashboard, activity, budgets, goals, analytics, settings
    services/      SMS parsing/tracking, database, security, export
    widgets/       Shared UI components
  android/         Android platform project
  pubspec.yaml     Flutter dependencies
docs/              README banner and screenshots
```

## Contributing

Have a reproducible SMS parsing issue? Use a fictional or carefully redacted example when reporting it; never post real phone numbers, transaction IDs or financial details.

[Report an issue](https://github.com/elorm-ye/Budget-Boss/issues) · [Open a pull request](https://github.com/elorm-ye/Budget-Boss/pulls)

<div align="center">

**Built for Ghana. Your money, your rules.**

</div>
